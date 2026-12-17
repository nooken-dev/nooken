// Stream one Windows-side snapshot into ext4. No Linux compiler, game client
// or compositor needs a mounted drive or access to the user's existing checkout.
import {execFileSync, spawn} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {pipeline} from 'node:stream/promises';

const cwd = fileURLToPath(new URL('../../', import.meta.url));
const prefix = ['--distribution', 'PuffinBay', '--user', 'puffin', '--cd', '~', '--exec'];
const options = {cwd, windowsHide: true};
const native = process.argv.includes('--native');
const linux = (...args) => execFileSync('wsl.exe', [...prefix, ...args], {...options, encoding: 'utf8'});
const root = '.cache/puffin/unreal';
const staging = linux('bash', '-ec',
  'umask 077; cd "$HOME"; test "$(stat -f -c %T .)" = ext2/ext3; ' +
  'mkdir -p .cache/puffin/unreal; mktemp -d .cache/puffin/unreal/incoming.XXXXXXXX').trim();
if (!/^\.cache\/puffin\/unreal\/incoming\.[A-Za-z0-9]{8}$/.test(staging)) throw Error('Invalid WSL staging path.');

function finished(child) {
  return new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('exit', code => code === 0 ? resolve() : reject(Error(child.spawnfile + ' exited with ' + code)));
  });
}

try {
  // Only tracked game and engine sources and assets travel. Never
  // copy Saved, user profiles, private project folders, .git or dependency trees.
  const files = execFileSync('git', ['ls-files', '-z', '--', 'art', 'bridge', 'game', 'island', 'linux',
    'models', 'native', 'unreal', 'workbench'], options);
  if (!files.length || !files.includes('linux/unreal-backend.sh')) throw Error('Missing tracked Linux backend.');
  const tar = spawn('tar.exe', ['-cf', '-', '--null', '-T', '-'],
    {...options, stdio: ['pipe', 'pipe', 'inherit']});
  const extract = spawn('wsl.exe', [...prefix, 'tar', '-xf', '-', '-C', staging, '--no-same-owner'],
    {...options, stdio: ['pipe', 'inherit', 'inherit']});
  const done = Promise.all([finished(tar), finished(extract), pipeline(tar.stdout, extract.stdin)]);
  tar.stdin.end(files);
  await done;
  const publish = [
    'set -euo pipefail', 'cd "$HOME/.cache/puffin/unreal"', 'exec 7>sync.lock', 'flock 7',
    'test -f "$1/linux/bridge/Cargo.toml"', 'test -f "$1/island/project.godot"',
    'test ! -L source', 'test ! -e source || test -f source/.puffin-snapshot',
    'touch "$1/.puffin-snapshot"', 'mkdir -p source',
    'rsync -a --delete --exclude=/unreal/Binaries --exclude=/unreal/Saved --exclude=/unreal/Intermediate ' +
      '--exclude=/unreal/DerivedDataCache --exclude=/unreal/Content/Paint --exclude=/unreal/Content/Bay -- "$1/" source/',
    'cd source', 'echo "Linux source and assets in $PWD ($(stat -f -c %T .))"',
    'bash linux/unreal-backend.sh --build',
    ...(native ? ['bash unreal/Tools/BakeLinux.sh'] : []),
  ].join('\n');
  execFileSync('wsl.exe', [...prefix, 'bash', '-c', publish, 'setup', staging.slice(root.length + 1)],
    {...options, stdio: 'inherit'});
} finally {
  linux('rm', '-rf', '--', staging);
}
