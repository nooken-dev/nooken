import { labels, translate, type Locale } from './site'
import { clone, hello, installLinux, mcpTest, pluginCommand, zipInstructions, qa, webBuild, wslAdapter } from './commands'

export const playerIds = ['linux', 'windows', 'wsl', 'mac', 'utm', 'web'] as const
export const creatorIds = ['plugins', 'assets', 'mcp', 'agents'] as const
export const guideIds = [...playerIds, ...creatorIds]
export type GuideId = typeof guideIds[number]

export function guideNames(locale: Locale): Record<GuideId, string> {
  const c = labels(locale)
  const t = translate(locale)
  return {
    linux: 'Linux', web: 'Web',
    windows: t('Windows demo', 'Windows 体验版', 'Demo para Windows'), wsl: 'Windows · WSL',
    mac: t('macOS app', 'macOS 应用', 'App para macOS'), utm: 'macOS · UTM',
    plugins: c.plugins, assets: c.assets, mcp: c.mcp, agents: c.agents,
  }
}

export function platformOptions(locale: Locale) {
  const t = translate(locale)
  return [
    { name: 'Windows', icon: 'windows', choices: [
      { id: 'wsl', label: t('WSL · Linux apps', 'WSL · Linux 应用', 'WSL · Apps Linux') },
      { id: 'windows', label: t('Native demo', '原生体验版', 'Demo nativa') },
    ] },
    { name: 'macOS', icon: 'apple', choices: [
      { id: 'mac', label: t('Native app', '原生应用', 'App nativo') },
      { id: 'utm', label: t('UTM · Linux VM', 'UTM · Linux 虚拟机', 'UTM · VM Linux') },
    ] },
  ] as const
}

export type Syntax = 'sh' | 'powershell' | 'toml' | 'json'
export type Step = [heading: string, text: string, code?: string, syntax?: Syntax]
export type Guide = { intro: string; steps: Step[]; sources: string[]; links?: [label: string, url: string][] }

export function guides(locale: Locale): Record<GuideId, Guide> {
  const t = translate(locale)
  const fromSource: Step = [
    t('Get the source', '获取源码', 'Obtenha o código'),
    t('Clone Nooken with Git. Run the remaining commands from the repository root.',
      '用 Git 克隆 Nooken。之后的命令请在仓库根目录执行。',
      'Clone o Nooken com o Git. Execute os próximos comandos na raiz do projeto.'),
    clone,
  ]
  const workflow: Step = [
    t('Build all trials', '构建全部体验版', 'Compile as demonstrações'),
    t('Open the website workflow (website.yml) in GitHub Actions. See docs/Website.md for build and download instructions. Trial builds don’t update automatically.',
      '在 GitHub Actions 中选择网站工作流 (website.yml)。构建与下载说明见 docs/Website.md。体验版不会自动更新。',
      'No GitHub Actions, selecione o fluxo do site (website.yml). Veja como compilar e baixar os arquivos em docs/Website.md. As demos não são atualizadas automaticamente.'),
  ]
  const firstWalk: Step = [
    t('Take a walk', '在岛上走走', 'Dê uma volta'),
    t('Click open ground or use WASD to walk. Drag with the right mouse button to orbit, scroll to zoom and press E near a prop to use it. B opens Builder. Esc takes you back.',
      '点击空地或用 WASD 行走。按住鼠标右键拖动可环视，滚轮可缩放。在物品附近按 E 使用，按 B 打开建造菜单，按 Esc 返回。',
      'Clique no chão ou use WASD para andar. Arraste com o botão direito para girar a câmera e use a roda para ajustar o zoom. Pressione E perto de um objeto para usá-lo, B para construir e Esc para voltar.'),
  ]
  const adapter: Step = [
    t('Connect over stdio', '通过 stdio 连接', 'Conecte por stdio'),
    t('Start one Linux player. In a trusted local client, create a stdio server named puffin-bay with the absolute path to this launcher. Use the same Linux account and XDG_RUNTIME_DIR as the game. Reconnect to refresh the tool list.',
      '启动一个 Linux 游戏实例。在可信的本地客户端中创建名为 puffin-bay 的 stdio 服务，命令使用下列启动器的绝对路径。账号与 XDG_RUNTIME_DIR 须与游戏一致。重新连接可刷新工具列表。',
      'Abra uma única instância no Linux. Em um cliente local de confiança, crie um servidor stdio chamado puffin-bay com o caminho absoluto deste programa. Use a mesma conta Linux e o mesmo XDG_RUNTIME_DIR do jogo. Reconecte para atualizar a lista de ferramentas.'),
    '~/.local/bin/landside-mcp',
  ]
  const ubuntuInstall = 'cd ~\nsudo apt update\nsudo apt install git software-properties-common\nsudo add-apt-repository universe\n' + installLinux + ' --mode alongside'
  const verification: Step = [
    t('Test in isolation', '隔离测试', 'Teste em um perfil isolado'),
    t('In a fresh shell with Linux build dependencies and Godot 4.8 on PATH, stage the QA project in a temporary directory. This checks ZIP handling without using a player’s save.',
      '打开新终端，确保已装好 Linux 构建依赖，且 PATH 中有 Godot 4.8。将测试工程放到临时目录，验证 ZIP 处理流程，避免使用玩家存档。',
      'Em um terminal novo com as dependências Linux e Godot 4.8 no PATH, prepare o projeto de testes em um diretório temporário. Assim você verifica o tratamento de ZIPs sem usar o jogo salvo de ninguém.'),
    qa,
  ]
  return {
    linux: {
      intro: t('Nooken runs on x86-64 systems with Omarchy, Arch Linux or Ubuntu 24.04 and newer. You’ll need a working graphics driver, Git and sudo.',
        '在 x86-64 的 Omarchy、Arch Linux 或 Ubuntu 24.04 及以上系统上使用完整的 Wayland 桌面。请准备好显卡驱动、Git 和 sudo。',
        'Use o ambiente Wayland completo no Omarchy, Arch Linux ou Ubuntu 24.04 e posteriores, em x86-64. Você precisa de um driver gráfico funcional, Git e sudo.'),
      steps: [
        [t('Run the installer', '运行安装程序', 'Execute o instalador'),
         t('Update Arch Linux or Omarchy first. On Ubuntu, enable Universe. Sign in to Wayland with your usual account and run these commands from your home directory. The installer sets up system packages, Rust, Godot 4.8 and Nooken.',
           '先更新 Arch 或 Omarchy。Ubuntu 用户请开启 Universe。在 Wayland 会话的主目录中执行下列命令。安装程序会准备系统包、Rust、Godot 4.8 和受管理的游戏版本。',
           'Atualize o Arch ou o Omarchy primeiro. No Ubuntu, habilite o Universe. Execute na sua pasta pessoal em uma sessão Wayland. O instalador prepara pacotes do sistema, Rust, Godot 4.8 e o jogo gerenciado.'), installLinux],
        [t('Choose how to start', '选择启动方式', 'Escolha como iniciar'),
         t('Choose “Alongside your desktop” to keep your current login and lock screen. “Boot into Landside” changes the next boot and requires sudo. Save your work first. Use your Linux password at the lock screen. To reopen the game from your usual desktop, use the app menu or this command.',
           '选择“与桌面并行”可保留原有登录和锁屏界面。“开机进入 Landside”需要 sudo，并会改变下次开机的启动方式。请先保存工作，使用 Linux 密码解锁。在常规桌面上可通过应用菜单或下方命令重新打开游戏。',
           'Escolha “Alongside your desktop” para manter o login e o bloqueio atuais. “Boot into Landside” altera a próxima inicialização e exige sudo. Salve o trabalho antes e use a senha Linux para desbloquear. No ambiente habitual, reabra pelo menu ou com este comando.'), '~/.local/bin/landside'],
        [t('Choose your plugins', '选择插件', 'Escolha seus plugins'),
         t('On the “Choose plugins” screen, keep the suggested defaults or switch individual plugins on or off for your first island. Change your choices later in Settings → Integrations → Plugins.',
           '在“选择插件”界面，可保留建议的默认选项，也可为你的第一座小岛单独启用或关闭插件。之后可以在设置 → 集成 → 插件中修改。',
           'Na tela “Choose plugins”, mantenha as sugestões ou escolha quais plugins ativar na sua primeira ilha. Você pode mudar essas opções depois em Configurações → Integrações → Plugins.')],
        firstWalk,
        [t('Open a real app', '启动真实应用', 'Abra um aplicativo real'),
         t('Select a computer on the island. Use Ctrl + Alt + A to launch an installed app, F8 to see its windows and Super + P to pause the island while working. Linked folders are live. Check your revision in Settings → System → Game updates.',
           '在岛上选择一台电脑。按 Ctrl + Alt + A 启动已安装的应用，F8 查看窗口，Super + P 在工作时暂停小岛。关联文件夹中的编辑会直接写入原文件。版本可在设置 → 系统 → 游戏更新中查看。',
           'Escolha um computador na ilha. Use Ctrl + Alt + A para abrir um aplicativo instalado, F8 para ver as janelas e Super + P para pausar a ilha enquanto trabalha. Alterações nas pastas vinculadas afetam os originais. Confira a versão em Configurações → Sistema → Atualizações do jogo.')],
        [t('Restore your desktop', '恢复原桌面', 'Restaure o ambiente anterior'),
         t('From another terminal or Ctrl + Alt + F3, sign in as the same player and run the recovery command. Reboot when ready. Your island remains under ~/.local/share/GameOS/Puffin Bay with standard XDG paths.',
           '在另一个终端或通过 Ctrl + Alt + F3 使用同一账号登录，执行恢复命令。准备好后重启。使用标准 XDG 路径时，小岛存档仍保存在 ~/.local/share/GameOS/Puffin Bay。',
           'Abra outro terminal ou pressione Ctrl + Alt + F3, entre com a mesma conta e execute a recuperação. Reinicie quando puder. Com os caminhos XDG padrão, a ilha permanece em ~/.local/share/GameOS/Puffin Bay.'),
         'cd ~/nooken\nbash platform/linux/install.sh --restore-desktop'],
      ],
      sources: ['docs/LinuxInstall.md', 'docs/DesktopKeys.md', 'docs/Linux.md'],
    },
    windows: {
      intro: t('The native Windows demo is a standalone game. Play for one session without launching or managing app windows. Choose WSL to work with Linux apps.',
        'Windows 原生体验版是独立游戏，进度仅保留一次会话，无法启动或管理应用窗口。如需使用 Linux 应用，请选择 WSL。',
        'A demo nativa para Windows é um jogo independente. Explore a ilha por uma sessão sem abrir ou gerenciar janelas. Use o WSL para trabalhar com apps Linux.'),
      steps: [
        [t('Get the Windows demo', '获取 Windows 体验版', 'Obtenha a demo'),
         t('Use Windows x64 with an OpenGL driver. If there’s no download here, open the website workflow on GitHub. Download and extract the landside-site artifact from a successful run. Look in trial/windows for Landside-Trial.exe.',
           '请使用支持 OpenGL 的 Windows x64 电脑。若本站没有下载链接，请打开 GitHub 上的网站工作流，从成功的运行记录下载并解压 landside-site，在 trial/windows 中找到 Landside-Trial.exe。',
           'Use o Windows x64 com driver OpenGL. Se o download não aparecer aqui, abra o fluxo do site no GitHub. Baixe e extraia o artefato landside-site de uma execução bem-sucedida. Procure Landside-Trial.exe em trial/windows.')],
        [t('Run the trial', '运行体验版', 'Abra a demonstração'),
         t('Double-click the EXE or use PowerShell in its folder. There’s no installer. Pressing F8 shows a reminder about the Linux version.',
           '双击 EXE，或在文件所在目录打开 PowerShell 并执行以下命令。无需安装。按 F8 会显示 Linux 版本提示。',
           'Clique duas vezes no EXE ou execute este comando no PowerShell na pasta do arquivo. Não há instalador. F8 mostra um aviso sobre a versão Linux.'),
         '.\\Landside-Trial.exe', 'powershell'],
        firstWalk,
      ],
      links: [['GitHub Actions', 'https://github.com/milewski/puffin-bay/actions/workflows/website.yml']],
      sources: ['docs/Website.md'],
    },
    wsl: {
      intro: t('Run Nooken in Ubuntu alongside Windows. WSL 2 and WSLg let you arrange Linux apps on the island. Windows still handles your Windows apps, login and lock screen.',
        '通过 WSL 2 和 WSLg 在 Ubuntu 中运行 Nooken，在岛上管理 Linux 应用。Windows 仍负责原生应用、登录和锁屏。',
        'Use o Ubuntu ao lado do Windows. Com WSL 2 e WSLg você organiza apps Linux na ilha. O Windows continua cuidando dos apps do Windows, do login e da tela de bloqueio.'),
      steps: [
        [t('Install Ubuntu in WSL 2', '在 WSL 2 中安装 Ubuntu', 'Instale o Ubuntu no WSL 2'),
         t('Use an x64 PC with Windows 11 or Windows 10 build 19044 or newer and a current graphics driver. If you have Ubuntu 24.04 or newer on WSL 2, skip this step. Otherwise open PowerShell as administrator and restart if prompted.',
           '请使用显卡驱动已更新的 x64 电脑，系统为 Windows 11 或 Windows 10 内部版本 19044 及以上。若已有 WSL 2 和 Ubuntu 24.04 或更新版本，请跳过此步。否则以管理员身份打开 PowerShell，按提示重启。',
           'Use um PC x64 com Windows 11 ou Windows 10 build 19044 ou posterior e driver gráfico atualizado. Se já tiver Ubuntu 24.04 ou posterior no WSL 2, pule esta etapa. Caso contrário, abra o PowerShell como administrador e reinicie se solicitado.'),
         'wsl --install -d Ubuntu-24.04', 'powershell'],
        [t('Check WSLg', '检查 WSLg', 'Verifique o WSLg'),
         t('Open Ubuntu from Start and create your Linux account if prompted. Run this in Ubuntu. If the result is empty, save your work, run wsl --update and wsl --shutdown in PowerShell, then reopen Ubuntu.',
           '从开始菜单打开 Ubuntu，按提示创建 Linux 账户。在 Ubuntu 执行以下命令。若结果为空，保存工作，在 PowerShell 中依次执行 wsl --update 和 wsl --shutdown，再次打开 Ubuntu。',
           'Abra o Ubuntu pelo menu Iniciar e crie sua conta Linux se necessário. Rode este comando no Ubuntu. Se a saída estiver vazia, salve o trabalho, execute wsl --update e wsl --shutdown no PowerShell e reabra o Ubuntu.'),
         'echo "$WAYLAND_DISPLAY"'],
        [t('Linux apps through WSLg', '通过 WSLg 使用 Linux 应用', 'Aplicativos Linux no WSLg'),
         t('Run these commands in Ubuntu. They enable Universe and install Nooken from your Linux home. Alongside mode opens the island in a window on your Windows desktop.',
           '在 Ubuntu 中执行以下命令，启用 Universe 并从 Linux 主目录安装 Nooken。并行模式会在 Windows 桌面打开小岛窗口。',
           'Execute no Ubuntu para habilitar o Universe e instalar o Nooken na pasta pessoal Linux. O modo em paralelo abre a ilha em uma janela na área de trabalho do Windows.'), ubuntuInstall],
        [t('Open the island again', '重新打开小岛', 'Reabra a ilha'),
         t('Run this from Ubuntu. Press F8 at a desk to open Linux apps. Use Ctrl + left Alt for Super shortcuts if Windows intercepts the Windows key.',
           '在 Ubuntu 中执行以下命令。在桌边按 F8 打开 Linux 应用。如果 Windows 拦截了徽标键，请用 Ctrl + 左 Alt 代替 Super。',
           'Execute no Ubuntu. Pressione F8 na mesa para abrir apps Linux. Se o Windows interceptar a tecla Super, use Ctrl + Alt esquerdo.'), '~/.local/bin/landside'],
      ],
      links: [['WSL 2', 'https://learn.microsoft.com/en-us/windows/wsl/install'], ['WSLg', 'https://learn.microsoft.com/en-us/windows/wsl/tutorials/gui-apps']],
      sources: ['docs/LinuxInstall.md', 'docs/Linux.md', 'docs/DesktopKeys.md'],
    },
    utm: {
      intro: t('Use UTM to run the Linux desktop in a virtual machine. Nooken manages apps inside Ubuntu. This route is experimental, especially on Apple silicon where x86-64 emulation can be slow.',
        '通过 UTM 虚拟机运行 Linux 桌面。Nooken 只管理 Ubuntu 内的应用。这是实验性方案，尤其在 Apple 芯片上模拟 x86-64 时可能很慢。',
        'Use o UTM para rodar o desktop Linux em uma máquina virtual. O Nooken gerencia apps dentro do Ubuntu. Este modo é experimental, sobretudo em Macs com chip Apple, onde a emulação x86-64 pode ser lenta.'),
      steps: [
        [t('Create a Linux VM', '创建 Linux 虚拟机', 'Crie uma VM Linux'),
         t('Install UTM and download the Ubuntu Desktop 24.04 LTS AMD64 ISO. Create a Linux VM. On Apple silicon choose Emulate and x86_64. On an Intel Mac choose Virtualize and x86_64. The installer requires an x86-64 guest.',
           '安装 UTM 并下载 Ubuntu Desktop 24.04 LTS AMD64 镜像。创建 Linux 虚拟机。在 Apple 芯片上选择 Emulate 和 x86_64，在 Intel Mac 上选择 Virtualize 和 x86_64。安装程序要求虚拟机使用 x86-64。',
           'Instale o UTM e baixe a ISO do Ubuntu Desktop 24.04 LTS AMD64. Crie uma VM Linux. Com chip Apple, escolha Emulate e x86_64. Em um Mac Intel, escolha Virtualize e x86_64. O instalador exige um sistema x86-64.')],
        [t('Start Ubuntu', '启动 Ubuntu', 'Inicie o Ubuntu'),
         t('Select the ISO as the boot image. Allow room for a desktop and build tools, for example 8 GB of memory and 64 GB of disk. Choose a GPU-supported VirtIO display if available. Install Ubuntu on the virtual disk, eject the ISO and restart the VM.',
           '选择 ISO 作为启动镜像。为桌面和构建工具分配足够资源，例如 8 GB 内存和 64 GB 磁盘。如可用，请选择支持 GPU 的 VirtIO 显示设备。在虚拟磁盘安装 Ubuntu，弹出 ISO 后重启虚拟机。',
           'Selecione a ISO para iniciar. Reserve espaço para o desktop e a compilação, por exemplo, 8 GB de memória e 64 GB de disco. Escolha uma tela VirtIO com suporte a GPU se disponível. Instale o Ubuntu no disco virtual, ejete a ISO e reinicie a VM.')],
        [t('Check the guest session', '检查虚拟机环境', 'Confira a sessão da VM'),
         t('Sign in to Ubuntu and open Terminal. Expect x86_64 and wayland. If you see x11, sign out and select the Ubuntu Wayland session at login. An aarch64 guest needs to be recreated as x86_64.',
           '登录 Ubuntu 并打开终端。预期输出为 x86_64 和 wayland。如果显示 x11，请注销后在登录界面选择 Ubuntu Wayland 会话。aarch64 虚拟机需要以 x86_64 重新创建。',
           'Abra o Terminal no Ubuntu. O resultado deve ser x86_64 e wayland. Se aparecer x11, encerre a sessão e selecione o Ubuntu com Wayland ao entrar. Recrie uma VM aarch64 como x86_64.'),
         'uname -m\necho "$XDG_SESSION_TYPE"'],
        [t('Install inside Ubuntu', '在 Ubuntu 内安装', 'Instale no Ubuntu'),
         t('Run these commands in the VM as your Ubuntu user. The installer opens Nooken alongside the Ubuntu desktop. Keep the VM running while you use it.',
           '使用 Ubuntu 账户在虚拟机中执行以下命令。安装程序会在 Ubuntu 桌面打开 Nooken。使用时请保持虚拟机运行。',
           'Execute na VM com seu usuário do Ubuntu. O instalador abre o Nooken junto ao desktop. Mantenha a VM em execução durante o uso.'), ubuntuInstall],
        [t('If graphics fail', '如果显示异常', 'Se houver falha gráfica'),
         t('If Vulkan fails, try the OpenGL renderer in an Ubuntu terminal. If the island still won’t open, check the virtual display and guest drivers in UTM. 3D support depends on the VM and host.',
           '如果 Vulkan 启动失败，请在 Ubuntu 终端中尝试 OpenGL。若仍无法打开小岛，请检查 UTM 虚拟显示设备和虚拟机驱动。3D 支持取决于虚拟机和宿主机。',
           'Se o Vulkan falhar, tente o OpenGL no terminal do Ubuntu. Se a ilha ainda não abrir, confira a tela virtual e os drivers da VM no UTM. O suporte a 3D depende da VM e do Mac.'),
         'PUFFIN_RENDERER=gl ~/.local/bin/landside'],
      ],
      links: [['UTM', 'https://mac.getutm.app/'], ['Ubuntu Desktop', 'https://releases.ubuntu.com/24.04/'], ['UTM GPU', 'https://docs.getutm.app/settings-qemu/devices/display/']],
      sources: ['docs/LinuxInstall.md', 'docs/Linux.md'],
    },
    mac: {
      intro: t('The universal Mac trial requires macOS 13+ on Apple Silicon or macOS 12+ on Intel. It is signed ad hoc, without Apple notarization or an updater. The separate native preview can connect to Mac windows.',
        '通用 Mac 体验版在 Apple 芯片机型上需要 macOS 13 及以上版本，在 Intel 机型上需要 macOS 12 及以上版本。它使用临时签名，未经 Apple 公证，也不含更新器。另有可连接 Mac 窗口的原生预览版。',
        'A demonstração universal para Mac exige macOS 13 ou posterior no Apple Silicon e macOS 12 ou posterior em Macs Intel. Usa assinatura ad hoc e não tem notarização da Apple nem atualizador. A prévia nativa separada permite conectar janelas do Mac.'),
      steps: [
        [t('Open the app', '打开应用', 'Abra o aplicativo'),
         t('When available, download Landside-Trial.zip and unpack it in Finder. Open the included application. macOS may block an unnotarized app. Confirm its origin with the person who built it before continuing.',
           '体验包可用时，下载 Landside-Trial.zip 并在访达中解压，然后打开其中的应用。macOS 可能拦截未经公证的应用。请先向构建者确认来源再继续。',
           'Quando disponível, baixe Landside-Trial.zip e descompacte no Finder. Abra o aplicativo incluído. O macOS pode bloquear aplicativos sem notarização. Confirme a origem com quem gerou a versão antes de prosseguir.')],
        firstWalk, workflow, fromSource,
        [t('Build the native preview', '构建原生预览版', 'Compile a prévia nativa'),
         t('For the separate native preview build on Apple Silicon, use macOS 14+, Xcode Command Line Tools, Rust 1.94+ and Godot 4.8 with matching macOS export templates. Choose an unused destination. Set GODOT to the editor executable if it is outside Applications.',
           '在 Apple 芯片的 Mac 上构建单独的原生预览版时，请使用 macOS 14+、Xcode 命令行工具、Rust 1.94+、Godot 4.8 和匹配的 macOS 导出模板。请选择未使用的目标路径。如果编辑器不在应用程序目录，请将 GODOT 设为可执行文件路径。',
           'Para compilar a prévia nativa separada no Apple Silicon, use macOS 14+, ferramentas de linha de comando do Xcode, Rust 1.94+ e Godot 4.8 com os modelos de exportação correspondentes para macOS. Escolha um destino livre. Defina GODOT com o caminho do executável se estiver fora de Aplicativos.'),
         'mkdir -p "$HOME/Applications"\nbash platform/macos/build.sh "$HOME/Applications/Nooken Preview.app"\nbash platform/macos/browser/build.sh\nopen "$HOME/Applications/Nooken Preview.app"'],
        [t('Connect a window', '连接窗口', 'Conecte uma janela'),
         t('In the native preview press F8. In-game windows require Screen & System Audio Recording for display and Accessibility for control. Reopen after granting access. Mac desktop mode launches external windows without either permission.',
           '在原生预览版中按 F8。要在游戏内显示窗口需授予屏幕与系统音频录制权限，控制窗口还需辅助功能权限。授权后重新打开应用。Mac 桌面模式可直接启动外部窗口，无需这两项授权。',
           'Na prévia nativa, pressione F8. A exibição de janelas no jogo exige Gravação de Tela e Áudio do Sistema e o controle exige Acessibilidade. Reabra o aplicativo ao conceder acesso. O modo Mac desktop abre janelas externas sem essas permissões.')],
      ],
      sources: ['docs/Website.md', 'platform/macos/README.md'],
    },
    web: {
      intro: t('Run the Godot island in a desktop browser with WebGL 2 and WebAssembly. Use a keyboard and mouse. The browser loads the sample locally without a game account or game server.',
        '在支持 WebGL 2 和 WebAssembly 的桌面浏览器中运行 Godot 小岛。需要键盘和鼠标。示例内容在浏览器中本地运行，无需游戏账号或游戏服务器。',
        'Abra a ilha do Godot em um navegador de computador com WebGL 2 e WebAssembly. Use teclado e mouse. A demonstração roda no navegador, sem conta ou servidor de jogo.'),
      steps: [
        [t('Start the island', '启动小岛', 'Inicie a ilha'),
         t('Open the Web trial and wait for the game files to load. Click inside the game for keyboard focus. Reloading starts a fresh session. If loading stalls, check hardware acceleration and retry in a compatible browser.',
           '打开网页版，等待游戏文件加载完成。点击游戏区域以接受键盘输入。刷新会重新开始体验。若加载停滞，请检查硬件加速并换用兼容的浏览器重试。',
           'Abra a demonstração web e aguarde os arquivos do jogo. Clique no jogo para ativar o teclado. Recarregar inicia uma nova sessão. Se o carregamento travar, confira a aceleração de hardware e tente outro navegador compatível.')],
        firstWalk, workflow, fromSource,
        [t('Preview just the site', '仅预览网站', 'Visualize apenas o site'),
         t('Use Node.js 24 with npm. This starts Astro with guides and the catalog. Return to the repository root before exporting the game.',
           '请使用 Node.js 24 和 npm。这会启动包含指南和目录的 Astro 网站。导出游戏前请返回仓库根目录。',
           'Use Node.js 24 com npm. Este comando abre o site Astro com guias e catálogo. Volte à raiz do repositório antes de exportar o jogo.'),
         'cd website && npm ci && npm run dev'],
        [t('Include the trials', '加入体验包', 'Inclua as demonstrações'),
         t('On Linux, follow docs/Website.md for the Godot editor, matching templates and native bridge. Replace the example paths and use a fresh output directory. Open the preview URL printed in your terminal. The Web build needs HTTP or HTTPS.',
           '在 Linux 上参照 docs/Website.md 准备 Godot 编辑器、匹配的导出模板和原生桥接库。替换示例路径，使用新的输出目录。打开终端显示的预览链接。网页版需要 HTTP 或 HTTPS。',
           'No Linux, siga docs/Website.md para preparar o editor Godot, os modelos da mesma versão e a ponte nativa. Substitua os caminhos de exemplo e escolha um novo diretório de saída. Abra a URL indicada no terminal. A versão web requer HTTP ou HTTPS.'), webBuild],
      ],
      sources: ['docs/Website.md', 'scripts/ui_runtime_export.py'],
    },
    plugins: {
      intro: t('Add a command, model, wearable or file viewer with an API 1 ZIP. Use a first-party source plugin for changes that need game hooks.',
        '通过 API 1 ZIP 添加命令、模型、穿戴物品或文件查看器。需要引擎钩子的功能请使用第一方源码插件。',
        'Adicione comandos, modelos, acessórios ou visualizadores de arquivos com um ZIP da API 1. Para usar interfaces internas do jogo, desenvolva uma extensão de código do próprio projeto.'),
      steps: [
        fromSource,
        [t('Build Hello Island', '构建 Hello Island', 'Compile Hello Island'),
         t('Start with tests/plugins/fixtures/hello. Use Rust 1.94+, rustup and Python 3. The build puts plugin.json and the compiled Wasm guest at the root of a ZIP.',
           '从 tests/plugins/fixtures/hello 开始。请使用 Rust 1.94+、rustup 和 Python 3。构建会把 plugin.json 和编译后的 Wasm 模块放进 ZIP 根目录。',
           'Comece em tests/plugins/fixtures/hello com Rust 1.94+, rustup e Python 3. O pacote terá plugin.json e o módulo Wasm compilado na raiz do ZIP.'), hello],
        [t('Check the permissions', '检查权限', 'Confira as permissões'),
         t('Import target/plugins/hello-island.zip in Settings → Integrations → Plugins. Review notifications and hud, then enable. Run “Say hello” from Pockets → Add-ons. Check both the notice and the HUD status.',
           '在设置 → 集成 → 插件中导入 target/plugins/hello-island.zip。检查 notifications 与 hud 权限后启用。在口袋 → 扩展中运行“Say hello”，确认通知与 HUD 状态均可见。',
           'Importe target/plugins/hello-island.zip em Configurações → Integrações → Plugins. Confira notifications e hud e ative. Execute “Say hello” em Bolsos → Complementos. Verifique o aviso e o estado no HUD.')],
        [t('Write a manifest', '编写清单', 'Crie o manifesto'),
         t('Choose a lowercase dotted id outside puffin.* and supply name, version and api. Place plugin.json at the archive root. Limit each ZIP to 20 contributions, 64 entries, 16 MiB compressed and 24 MiB expanded. The host renders your labels and actions.',
           '使用小写分段 id，避开 puffin.*，并填写 name、version 和 api。将 plugin.json 放在 ZIP 根目录。最多 20 个贡献项、64 个条目，压缩后 16 MiB，解压后 24 MiB。标签和操作由宿主绘制。',
           'Escolha um id em minúsculas com pontos fora de puffin.* e defina name, version e api. Ponha plugin.json na raiz. Cada ZIP aceita 20 contribuições, 64 entradas, 16 MiB compactados e 24 MiB descompactados. O jogo desenha rótulos e ações.')],
        [t('Install a sample ZIP', '安装示例 ZIP', 'Instale um ZIP de exemplo'), zipInstructions(locale), pluginCommand('harbor-notes')],
        [t('Use the source adapter', '用源码适配器安装', 'Use o adaptador do projeto'),
         t('If using a source checkout, put the downloaded ZIP in the repository root and run this alternative command from there.',
           '如果使用源码工作副本，把下载的 ZIP 放到仓库根目录，并在该目录运行下方替代命令。',
           'Se usa uma cópia do código, coloque o ZIP baixado na raiz do projeto e execute este comando alternativo lá.'), pluginCommand('harbor-notes', true)],
        [t('Try a source extension', '试用源码扩展', 'Teste uma extensão de código'),
         t('In a configured Linux checkout, launch with Office as the selected optional extension. This selection applies to that build. Source archives from scripts/package-plugin.py are build inputs and cannot be installed in the ZIP menu.',
           '在已配置的 Linux 工作副本中，仅选择 Office 这个可选扩展并启动。此选择对本次构建生效。scripts/package-plugin.py 输出的是构建所需的源码包，不能在 ZIP 菜单中安装。',
           'No projeto Linux configurado, inicie com Office como única extensão opcional. A seleção vale para essa compilação. Os arquivos gerados por scripts/package-plugin.py são insumos de compilação e não funcionam no menu de ZIPs.'), pluginCommand('office')],
        verification,
      ],
      sources: ['docs/Plugins.md', 'plugins/README.md', 'tests/plugins/fixtures/hello/plugin.json'],
    },
    assets: {
      intro: t('Use Shared Objects for persistent Builder pieces. Models placed from ZIP add-ons disappear when the session ends or the plugin is disabled.',
        '需要长期保留的建造部件应使用 Shared Objects。从 ZIP 扩展摆放的模型会在会话结束或禁用插件时消失。',
        'Use Shared Objects para peças permanentes do construtor. Modelos de complementos ZIP desaparecem ao terminar a sessão ou desativar o plugin.'),
      steps: [
        [t('Export one static GLB', '导出单个静态 GLB', 'Exporte um GLB estático'),
         t('Work in metres within 6 × 4 × 6 m (X, Y, Z). Export a single binary glTF 2.0 scene with triangles, standard materials and embedded PNGs. Omit animations, skins, cameras, custom properties and extensions. Keep each model within 8 MiB, 48 nodes, 24 meshes, 40 surfaces and 30,000 triangles.',
           '以米为单位，在 6 × 4 × 6 米（X、Y、Z）内建模。导出单一的二进制 glTF 2.0 场景，使用三角面、标准材质和内嵌 PNG。移除动画、蒙皮、相机、自定义属性和扩展。每个模型最多 8 MiB、48 个节点、24 个网格、40 个表面和 30,000 个三角面。',
           'Trabalhe em metros dentro de 6 × 4 × 6 m (X, Y, Z). Exporte uma cena glTF 2.0 binária com triângulos, materiais padrão e PNGs incorporados. Remova animações, esqueletos, câmeras, propriedades extras e extensões. Limites por modelo de 8 MiB, 48 nós, 24 malhas, 40 superfícies e 30.000 triângulos.')],
        [t('Create a collection', '创建集合', 'Crie uma coleção'),
         t('Get the running profile’s Shared Objects path from puffin_authoring. Create a harbor folder there, add a model named bench.glb and write collection.json last. Use stable IDs starting with a lowercase letter, at most 20 characters. The example below assumes your own bench model.',
           '调用 puffin_authoring 获取当前档案的 Shared Objects 路径。在其中创建 harbor 文件夹，放入 bench.glb 模型，最后写入 collection.json。使用以小写字母开头、最多 20 个字符的稳定 ID。下例需自备长椅模型。',
           'Consulte puffin_authoring para descobrir o caminho de Shared Objects do perfil atual. Crie a pasta harbor, copie seu modelo bench.glb e grave collection.json por último. Use identificadores estáveis de até 20 caracteres iniciados com letra minúscula. O exemplo usa seu próprio banco.'),
         JSON.stringify({api:1,id:'harbor',name:'Harbor',objects:[{id:'bench', name:'Bench',asset:'bench.glb'}]}, null, 2), 'json'],
        [t('Import through MCP', '通过 MCP 导入', 'Importe pelo MCP'),
         t('Alternatively pass this example to puffin_import_collection with your absolute adapter-side path. Replace the path first. Reuse the object ID for updates. Each collection holds up to 20 objects and 24 MiB of referenced files.',
           '也可以将下例传给 puffin_import_collection。请先替换为适配器所在系统的绝对路径。更新时复用物品 ID。每个集合最多 20 个物品，引用文件总计不超过 24 MiB。',
           'Outra opção é enviar este exemplo a puffin_import_collection. Antes, substitua o caminho pelo absoluto na máquina do adaptador. Reutilize o ID ao atualizar. Cada coleção aceita 20 objetos e 24 MiB em arquivos referenciados.'),
         JSON.stringify({collection:'harbor',name:'Harbor',objects:[{id:'bench',name:'Bench',glb_path:'/home/puffin/project/bench.glb'}]},null,2), 'json'],
        [t('Check the piece', '检查部件', 'Confira a peça'),
         t('Read puffin_shared_objects for harbor and confirm loaded is true. Find shared.harbor.bench in puffin_build_catalog. Preview on free ground with puffin_build and preview=true, then place it and verify the ID with puffin_objects.',
           '用 puffin_shared_objects 查询 harbor，确认 loaded 为 true。在 puffin_build_catalog 中找到 shared.harbor.bench。先用 puffin_build 和 preview=true 在空地预览，再摆放，并用 puffin_objects 验证 ID。',
           'Consulte harbor com puffin_shared_objects e confirme loaded igual a true. Encontre shared.harbor.bench em puffin_build_catalog. Use puffin_build com preview=true em terreno livre, posicione a peça e confira o ID com puffin_objects.')],
      ],
      sources: ['platform/linux/mcp/README.md#import-models-through-mcp', 'docs/Plugins.md#models-and-wearables'],
    },
    mcp: {
      intro: t('The local Model Context Protocol adapter lets a trusted agent read the island and operate game tools. Live requests require a full Linux or WSL player.',
        '本地模型上下文协议（MCP）适配器可让可信智能体读取小岛并使用游戏工具。实时操作需要 Linux 或 WSL 完整版。',
        'O adaptador local do Model Context Protocol permite que um agente de confiança consulte a ilha e use ferramentas do jogo. Os pedidos ao vivo exigem a versão completa no Linux ou WSL.'),
      steps: [
        adapter,
        [t('Configure a Linux client', '配置 Linux 客户端', 'Configure um cliente Linux'),
         t('For Codex, replace the example home directory with your own and add this server to the client configuration. Tool discovery works offline. Read puffin_scene after connecting to check the live session.',
           '以 Codex 为例，将示例主目录替换为自己的路径，把此服务添加到客户端配置。离线时可列出工具。连接后读取 puffin_scene 来检查实时会话。',
           'No Codex, substitua a pasta pessoal de exemplo pela sua e adicione o servidor à configuração do cliente. A lista de ferramentas funciona offline. Consulte puffin_scene após conectar para conferir a sessão.'),
         '[mcp_servers.puffin-bay]\ncommand = "/home/puffin/.local/bin/landside-mcp"\nenv_vars = ["XDG_RUNTIME_DIR", "PUFFIN_CLIENT_TOKEN"]', 'toml'],
        [t('Connect from Windows', '从 Windows 连接', 'Conecte pelo Windows'),
         t('Launch the adapter inside the WSL distribution that runs the game. Set WSL_UTF8=1 in the client environment. Substitute your distribution, account and home directory for the example values.',
           '在运行游戏的 WSL 发行版中启动适配器。在客户端环境设置 WSL_UTF8=1。请将示例中的发行版、账号和主目录换成实际值。',
           'Inicie o adaptador na distribuição WSL que executa o jogo. Defina WSL_UTF8=1 no ambiente do cliente. Ajuste distribuição, usuário e pasta pessoal no exemplo.'), wslAdapter, 'powershell'],
        [t('Choose access carefully', '管理访问权限', 'Escolha o acesso'),
         t('Any process running as this Linux user can submit requests while game.session.agent_tools_enabled is true in game/game.toml. This defaults to true. Set it to false to close access. Panel control and engine logs need separate player grants under Settings → Integrations → Agent access.',
           'game/game.toml 中的 game.session.agent_tools_enabled 默认为 true。开启时，以该 Linux 用户身份运行的进程都能提交请求。设为 false 可关闭访问。面板控制、引擎日志和会议资料需玩家在设置 → 集成 → 智能体访问中分别授权。',
           'Enquanto game.session.agent_tools_enabled estiver como true em game/game.toml, qualquer processo dessa conta Linux pode enviar pedidos. É o padrão. Use false para bloquear. Controle da interface, logs e fontes de reuniões exigem permissões separadas em Configurações → Integrações → Acesso do agente.')],
        [t('Test a checkout', '测试工作副本', 'Teste o código local'),
         t('From the repository root, use the development adapter as your client’s stdio command. For isolated tests see the agent handbook.',
           '在仓库根目录下使用开发适配器作为客户端的 stdio 命令。隔离测试详见智能体手册。',
           'Na raiz do projeto, use o adaptador de desenvolvimento como comando stdio do cliente. Para testes isolados, consulte o manual do agente.'),
         'bash platform/linux/mcp/launch.sh'],
      ],
      sources: ['platform/linux/mcp/README.md', 'game/game.toml', 'docs/WorkingAgents.md'],
    },
    agents: {
      intro: t('For a local coding agent working on Nooken or a live island. First check whether the player asked for a source change or an action in the running game.',
        '本手册供修改 Nooken 或操作实时小岛的本地编程智能体使用。先确认玩家希望修改源码还是在运行中的游戏内操作。',
        'Para agentes locais que trabalham no código ou na ilha. Confirme primeiro se o pedido é uma mudança no projeto ou uma ação no jogo em execução.'),
      steps: [
        [t('Read the project rules', '阅读项目规则', 'Leia as regras do projeto'),
         t('Start at AGENTS.md. Keep Godot edits in game/, optional extensions in plugins/, native integrations in platform/ and QA in tests/. Check game/game.toml and game/config.d/ for existing settings. Use game/config/game_config.gd and document new defaults, units and reload behavior.',
           '先读 AGENTS.md。Godot 修改放在 game/，可选扩展在 plugins/，原生集成在 platform/，测试在 tests/。检查 game/game.toml 和 game/config.d/ 中的现有设置。使用 game/config/game_config.gd，记录新默认值、单位和重载行为。',
           'Comece por AGENTS.md. Use game/ para Godot, plugins/ para extensões, platform/ para integração nativa e tests/ para testes. Confira game/game.toml e game/config.d/. Use game/config/game_config.gd e documente valores padrão, unidades e recarga.'),
         'git status --short\ngit rev-parse HEAD'],
        adapter,
        [t('Inspect before editing', '先检查再修改', 'Inspecione antes de editar'),
         t('Read puffin_scene and puffin_area. Query puffin_build_catalog for real kinds and dimensions. Preview edits with preview=true and check bounds and collisions. Commit only the requested edit and verify it with puffin_objects. After a timeout, read state before retrying. Refresh IDs after travel or restart.',
           '读取 puffin_scene 和 puffin_area。用 puffin_build_catalog 获取实际类型与尺寸。通过 preview=true 检查边界与碰撞。仅应用玩家请求的修改，用 puffin_objects 验证。超时后先检查状态再重试。旅行或重启后刷新 ID。',
           'Leia puffin_scene e puffin_area. Consulte tipos e dimensões em puffin_build_catalog. Confira limites e colisões com preview=true. Aplique somente a mudança pedida e verifique com puffin_objects. Após um tempo limite, confira o estado antes de repetir. Atualize os IDs após viajar ou reiniciar.')],
        [t('Respect session grants', '遵守会话授权', 'Respeite as permissões'),
         t('Never grant yourself panel or file access. A window mirror grants no pixel access. Keep secrets out of prompts. Close an app only on request and check for unsaved work.',
           '不要自行授予面板或文件访问权限。镜像窗口不会授予像素访问权限。不要在提示中加入秘密。仅按请求关闭应用，并检查是否有未保存的工作。',
           'Nunca conceda a si mesmo acesso a painéis ou arquivos. Espelhar uma janela não dá acesso aos pixels. Evite segredos nos pedidos. Feche aplicativos só a pedido e confira se há alterações pendentes.')],
        [t('Stage an add-on', '暂存扩展', 'Prepare um complemento'),
         t('Read puffin_authoring. Place the ZIP in Plugins/Incoming and inspect it with puffin_install_plugin using filename. Check permissions, then repeat with the returned digest. For upgrades increment the version and send installed_digest as replaces. Only a permission-free ZIP may use enable=true. Verify version, state and errors with puffin_plugins.',
           '读取 puffin_authoring。将 ZIP 放在 Plugins/Incoming，用 filename 调用 puffin_install_plugin 检查。核对权限后，带上返回的 digest 再次调用。升级需增加版本号，并将 installed_digest 作为 replaces。仅无权限请求的 ZIP 可设 enable=true。用 puffin_plugins 验证版本、状态和错误。',
           'Leia puffin_authoring. Coloque o ZIP em Plugins/Incoming e inspecione com puffin_install_plugin e filename. Confira as permissões e repita com o digest retornado. Para atualizar, aumente a versão e envie installed_digest em replaces. Somente ZIPs sem permissões aceitam enable=true. Verifique versão, estado e erros com puffin_plugins.')],
        verification,
        [t('Verify tool behavior', '验证工具行为', 'Verifique as ferramentas'),
         t('After staging QA, run the MCP suite in the same shell. For game screens, first read docs/ui-preview.html#guide, use game/ui/paint.gd and update docs/ui-preview/ alongside the game. Rebuild and check the preview with Python 3.11+. Report the tested revision and any checks you could not run.',
           '准备测试工程后，在同一终端执行 MCP 测试。修改游戏界面前先阅读 docs/ui-preview.html#guide，使用 game/ui/paint.gd，并同步更新 docs/ui-preview/。用 Python 3.11+ 重建并检查预览。报告已测试版本与未能运行的检查。',
           'Após preparar o projeto, execute os testes MCP no mesmo terminal. Para telas do jogo, leia primeiro docs/ui-preview.html#guide, use game/ui/paint.gd e atualize docs/ui-preview/ com o jogo. Recrie e confira a prévia com Python 3.11+. Informe a revisão testada e as verificações pendentes.'),
         mcpTest + '\npython3 scripts/ui_guide.py\npython3 scripts/ui_guide.py --check'],
      ],
      sources: ['AGENTS.md', 'platform/linux/mcp/skills/puffin-bay/SKILL.md', 'tests/README.md'],
    },
  }
}

// Use one fragment across translations so switching language keeps the current step.
const english = guides('en')
export function stepId(guide: GuideId, index: number) {
  return english[guide].steps[index][0].toLowerCase().replace(/[^a-z0-9]+/g, '-')
}
