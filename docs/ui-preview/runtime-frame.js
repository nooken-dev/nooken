(() => {
    const status = document.querySelector('#status');
    const canvas = document.querySelector('#canvas');
    const base = new URL('https://puffin-bay.invalid/');

    async function start(settings, options, port) {
        let nextRequest = 0;
        const waiting = new Map();
        const worklets = new Map();
        port.onmessage = ({data}) => {
            if (Number.isSafeInteger(data.command)) {
                try {
                    if (!options.capture || typeof window.puffinGameAction !== 'function') {
                        throw new Error('This export does not expose the capture controls');
                    }
                    if (data.args[0] === 'focus_canvas') {
                        canvas.focus({preventScroll: true});
                        port.postMessage({command:data.command, result:document.activeElement === canvas});
                        return;
                    }
                    if (data.args[0] === 'read') {
                        window.puffinReadState();
                        port.postMessage({command:data.command, result:window.puffinGameState});
                        return;
                    }
                    const value = window.puffinGameAction(...data.args);
                    port.postMessage({command:data.command, result:typeof value === 'object' ? null : value});
                } catch (error) {
                    port.postMessage({command:data.command, error:error.message});
                }
                return;
            }
            const resolve = waiting.get(data.id);
            if (!resolve) return;
            waiting.delete(data.id);
            resolve(data);
        };
        const nameOf = resource => {
            const url = new URL(typeof resource === 'string' || resource instanceof URL ? resource : resource.url, base);
            if (url.origin !== base.origin || url.search || url.hash) throw new Error('The game UI preview is offline');
            return decodeURIComponent(url.pathname.slice(1));
        };
        window.fetch = async resource => {
            const asset = nameOf(resource);
            const id = nextRequest++;
            const response = await new Promise(resolve => {
                waiting.set(id, resolve);
                port.postMessage({id, asset});
            });
            if (response.error) throw new Error(response.error);
            const body = new Blob([response.bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
            return new Response(body, {
                headers: {'Content-Type': response.file.type, 'Content-Length': response.file.size},
            });
        };
        if (typeof AudioWorklet !== 'undefined') {
            const loadModule = AudioWorklet.prototype.addModule;
            AudioWorklet.prototype.addModule = async function (path, settings) {
                const name = nameOf(path);
                if (!worklets.has(name)) {
                    worklets.set(name, fetch(path).then(response => response.blob()).then(blob => URL.createObjectURL(blob)));
                }
                return loadModule.call(this, await worklets.get(name), settings);
            };
        }
        Object.defineProperty(window, 'puffinPreview', {value: Object.freeze(options)});
        const unavailable = Engine.getMissingFeatures({threads: false});
        if (unavailable.length) throw new Error(unavailable.join('. '));
        const args = [...settings.args];
        if (options.capture && !args.includes('--audio-driver')) args.push('--audio-driver', 'Dummy');
        const engine = new Engine({
            ...settings, args, canvas,
            onExit: () => port.postMessage({status: 'closed'}),
            onPrintError: (...messages) => {
                console.error(...messages);
                if (options.capture) port.postMessage({diagnostic: messages.join(' ')});
            },
        });
        await engine.startGame();
        canvas.focus({preventScroll: true});
        status.hidden = true;
        port.postMessage({status: 'running'});
        let previous;
        setInterval(() => {
            const state = window.puffinGameState;
            if (!state) return;
            const current = JSON.stringify(state);
            if (previous === current) return;
            previous = current;
            port.postMessage({status: 'running', state});
        }, 100);
    }

    function connect(event) {
        if (event.source !== window.parent || event.data?.type !== 'puffin-preview' || !event.ports[0]) return;
        window.removeEventListener('message', connect);
        const port = event.ports[0];
        start(event.data.settings, event.data.options, port).catch(error => {
            status.textContent = error.message;
            port.postMessage({status: 'error', message: error.message});
        });
    }
    window.addEventListener('message', connect);
})();
