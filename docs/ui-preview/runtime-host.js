(() => {
    const dialog = document.querySelector('#live-game');
    const open = document.querySelector('#live-game-open');
    const back = document.querySelector('#live-game-back');
    const entry = document.querySelector('#live-game-export');
    const query = new URLSearchParams(location.search);
    const capture = query.has('capture') && query.get('capture') !== '0';
    let bundle;
    let frame;
    let channel;
    let nextCommand = 0;
    const commands = new Map();

    const decode = data => typeof Uint8Array.fromBase64 === 'function'
        ? Uint8Array.fromBase64(data)
        : Uint8Array.from(atob(data), char => char.charCodeAt(0));

    function guideRoute() {
        const view = document.body.dataset.view;
        if (view !== 'settings') return view;
        const selected = document.querySelector('.rail [data-nav][aria-current="page"]');
        return Object.keys(nativeTabs)[Number(selected?.dataset.nav)] || view;
    }

    function start() {
        if (dialog.open) return;
        bundle ||= JSON.parse(entry.textContent);
        frame = document.createElement('iframe');
        frame.title = 'Puffin Bay game UI';
        frame.setAttribute('sandbox', 'allow-scripts allow-pointer-lock');
        frame.allow = 'fullscreen';
        frame.srcdoc = bundle.document;
        channel = new MessageChannel();
        const port = channel.port1;
        const destination = frame;
        const requestedAppearance = query.get('appearance');
        const appearance = ['light', 'dark'].includes(requestedAppearance)
            ? requestedAppearance
            : (document.body.classList.contains('dark') ? 'dark' : 'light');
        const requested = query.get('route');
        const selected = requested ?? guideRoute();
        const sample = !capture && Object.hasOwn(bundle.entries, selected) ? bundle.entries[selected] : null;
        const route = sample?.route || (/^[a-z][a-z0-9_-]*$/.test(requested || '') ? requested : '');
        const platform = query.get('platform') === 'portable' ? 'portable' : 'omarchy';
        const options = {capture, appearance, platform, route};
        if (sample) options.entry_args = sample.args;
        const fps = Number(query.get('sample_fps'));
        if (capture && Number.isInteger(fps) && fps > 0 && fps <= 240) options.sample_fps = fps;
        port.onmessage = ({data}) => {
            const {id, asset, status, state, message, command, result, error, diagnostic} = data;
            if (diagnostic) {
                if (window.puffinRuntimeDiagnostics.length < 200) window.puffinRuntimeDiagnostics.push(diagnostic);
                return;
            }
            if (commands.has(command)) {
                const {resolve, reject} = commands.get(command);
                commands.delete(command);
                if (error) reject(new Error(error));
                else resolve(result);
                return;
            }
            if (status === 'closed') {
                dialog.close();
                return;
            }
            if (status) {
                dialog.dataset.status = status;
                if (state) window.puffinRuntimeState = state;
                if (message) dialog.dataset.error = message;
                return;
            }
            if (!Number.isSafeInteger(id)) return;
            if (!Object.hasOwn(bundle.assets, asset)) {
                port.postMessage({id, error: 'Asset is outside the offline export'});
                return;
            }
            const file = bundle.assets[asset];
            try {
                const bytes = decode(document.getElementById('live-game-asset-' + file.id).textContent);
                port.postMessage({id, file, bytes: bytes.buffer}, [bytes.buffer]);
            } catch (error) {
                port.postMessage({id, error: error.message});
            }
        };
        destination.addEventListener('load', () => {
            destination.contentWindow.postMessage({type: 'puffin-preview', settings: bundle.settings, options}, '*', [channel.port2]);
        }, {once: true});
        dialog.toggleAttribute('data-capture', capture);
        dialog.dataset.status = 'loading';
        dialog.removeAttribute('data-error');
        delete window.puffinRuntimeState;
        window.puffinRuntimeDiagnostics = [];
        dialog.append(destination);
        dialog.showModal();
        destination.focus();
    }

    if (capture) {
        window.puffinRuntimeCommand = (...args) => {
            if (!channel || dialog.dataset.status !== 'running') return Promise.reject(new Error('The game is loading'));
            return new Promise((resolve, reject) => {
                const command = nextCommand++;
                commands.set(command, {resolve, reject});
                channel.port1.postMessage({command, args});
            });
        };
    }

    open.addEventListener('click', start);
    open.disabled = false;
    back.addEventListener('click', () => dialog.close());
    dialog.addEventListener('close', () => {
        channel?.port1.close();
        for (const {reject} of commands.values()) reject(new Error('The game UI was closed'));
        commands.clear();
        frame?.remove();
        frame = channel = null;
        dialog.dataset.status = 'closed';
        open.focus();
    });
    if (query.get('game') === '1') start();
})();
