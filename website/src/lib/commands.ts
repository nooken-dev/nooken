import { repository, translate, type Locale } from './site'

export const clone = `git clone ${repository}.git
cd puffin-bay`

export const installLinux = clone + '\nbash platform/linux/install.sh'

export const webBuild = `python3 scripts/ui_runtime_export.py \\
  --godot /path/to/godot \\
  --templates /path/to/export_templates.tpz \\
  --native-bridge /path/to/libgameos_bridge.so \\
  --out /path/to/new/build \\
  --trial-site website/public/trial
cd website
npm ci
PUBLIC_PUFFIN_TRIALS=1 npm run build
npm run preview`

export const hello = `rustup target add wasm32-unknown-unknown
cargo build --locked --release --manifest-path tests/plugins/fixtures/hello/Cargo.toml \\
  --target wasm32-unknown-unknown --target-dir target/plugins/hello
python3 -m zipfile -c target/plugins/hello-island.zip tests/plugins/fixtures/hello/plugin.json \\
  target/plugins/hello/wasm32-unknown-unknown/release/puffin_hello.wasm`

export const qa = `qa=$(mktemp -d)
export PUFFIN_PLAYER_BUILD="$qa/build" PUFFIN_STAGE_QA=1
export XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_STATE_HOME="$qa/state"
bash scripts/launch/linux.sh --prepare
godot --headless --path "$qa/build/island" --audio-driver Dummy --script res://qa/plugins_test.gd`

export const mcpTest = `GODOT="$(command -v godot)" /usr/bin/python3 -I -B -m unittest discover -v -s tests/linux/mcp`

export const wslAdapter = 'wsl.exe -d PuffinBay -u puffin --exec /home/puffin/.local/bin/puffin-bay-mcp'

export function zipInstructions(locale: Locale) {
  return translate(locale)(
    'Download the ZIP and open a terminal in its folder. Keep one Linux or WSL island running with agent tools enabled. The command checks and installs the package. Review the publisher and permissions in Settings → Integrations → Plugins, then enable it there. You can also import the ZIP directly in that menu.',
    '下载 ZIP 并在所在目录打开终端。保持一个已启用智能体工具的 Linux 或 WSL 小岛运行。命令会检查并安装扩展包。请在设置 → 集成 → 插件中审核发布者和权限，然后手动启用。也可以直接在此菜单导入 ZIP。',
    'Baixe o ZIP e abra um terminal na pasta do arquivo. Mantenha apenas uma ilha Linux ou WSL aberta com ferramentas de agente ativadas. O comando verifica e instala o pacote. Revise a origem e as permissões em Configurações → Integrações → Plugins e ative-o lá. Também é possível importar o ZIP diretamente nesse menu.',
  )
}

export function pluginCommand(id: string, checkout = false) {
  if (id === 'breakwater' || id.startsWith('harbor-')) {
    const adapter = checkout ? 'python3 -I -B platform/linux/mcp/server.py' : '~/.local/bin/puffin-bay-mcp'
    return `${adapter} --install-plugin './${id}.zip'`
  }
  return id === 'phone'
    ? 'bash scripts/launch/linux.sh'
    : `PUFFIN_EXTERNAL_PLUGINS=${id} bash scripts/launch/linux.sh`
}
