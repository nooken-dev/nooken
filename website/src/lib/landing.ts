import { translate, type Locale } from './site'

export function landing(locale: Locale) {
  const t = translate(locale)
  return {
    hero: {
      first: t('A window manager', '可以玩的', 'Um gerenciador'),
      after: t('you can play.', '窗口管理器。', 'de janelas jogável.'),
      sentence: t(
        'Run your Linux apps and meet your coding agents on a 3D island.',
        '在 3D 小岛上运行 Linux 应用，和你的编程智能体见面。',
        'Use seus apps Linux e encontre seus agentes de programação em uma ilha 3D.',
      ),
      download: t('Download', '下载', 'Baixar'),
      photo: t('Zed and Chrome open above the shore in Landside, with the GIMP website in Chrome.',
        'Landside 的海岸上方打开了 Zed 和 Chrome 窗口，Chrome 正显示 GIMP 官网。',
        'Zed e Chrome abertos acima da orla no Landside, com o site do GIMP no navegador.'),
      film: t('Landside launch film', 'Landside 发布短片', 'Vídeo de lançamento de Landside'),
      seek: t('Film position', '视频进度', 'Posição do vídeo'),
      audio: t('Watch the film', '观看短片', 'Assista ao vídeo'),
      runtime: '0:46',
      pausePreview: t('Pause preview', '暂停预览', 'Pausar prévia'),
      playPreview: t('Play preview', '播放预览', 'Reproduzir prévia'),
      unmute: t('Turn on sound', '打开声音', 'Ativar som'),
      mute: t('Mute', '静音', 'Silenciar'),
      captions: t('Captions', '字幕', 'Legendas'),
      replay: t('Replay', '重新播放', 'Rever'),
      expand: t('Watch full screen', '全屏播放', 'Ver em tela cheia'),
      motion: t('Pause', '暂停', 'Pausar'),
      resume: t('Play', '播放', 'Reproduzir'),
    },
    demo: {
      title: t('Try the layouts.', '试试窗口布局。', 'Teste os layouts.'),
      intro: t('Drag a title bar to move a window. Pull an edge to resize it.', '拖动标题栏移动窗口，拖动边缘调整大小。', 'Arraste a barra de título para mover a janela ou uma borda para redimensioná-la.'),
      touch: t('Swipe across a title bar. Drag a handle to move or resize the window.',
        '沿标题栏横向滑动窗口，也可以拖动把手来移动或缩放。',
        'Deslize pela barra de título. Arraste uma alça para mover ou redimensionar a janela.'),
      keys: t('Use arrows to focus a neighbour or move a floating window. Shift and an arrow swap tiles. Use Ctrl and the arrow keys to resize.', '用方向键切换焦点或移动浮动窗口。按 Shift 和方向键交换平铺窗口，按 Ctrl 和方向键调整大小。', 'Use as setas para mudar o foco ou mover uma janela flutuante. Shift e uma seta trocam janelas de posição. Use Ctrl e as setas para redimensionar.'),
      replay: t('Replay', '重播', 'Repetir'),
      reset: t('Reset layout', '还原布局', 'Redefinir layout'),
      apps: [t('Editor', '编辑器', 'Editor'), t('Terminal', '终端', 'Terminal'), t('Agent', '智能体', 'Agente'), t('Files', '文件', 'Arquivos')],
      modes: {
        dwindle: t('Each window splits a pane. Drag one onto another to swap them.', '每个新窗口拆分一个区域。将一个窗口拖到另一个上方即可交换位置。', 'Uma nova janela divide um painel. Arraste sobre outra para trocar de lugar.'),
        tiled: t('Drag a window onto another to swap places in the grid.', '将一个窗口拖到另一个上方，即可在网格中交换位置。', 'Arraste uma janela sobre outra para trocá-las de lugar na grade.'),
        floating: t('Drag windows freely. Select one to bring it to the front.', '自由拖动窗口，点击即可将它移到最前面。', 'Arraste as janelas livremente. Selecione uma para trazê-la à frente.'),
        niri: t('Swipe sideways to change columns. Drag the active window’s edge to set its width.', '左右滑动切换窗口，拖动当前窗口的边缘调整列宽。', 'Deslize para trocar de coluna. Arraste a borda da janela ativa para ajustar a largura.'),
      },
      fallback: t('The dock offers four layouts.', '程序坞提供四种布局。', 'O dock oferece quatro layouts.'),
    },
    features: {
      title: t('Make it yours.', '打造你的桌面。', 'Do seu jeito.'),
      enlarge: t('Enlarge screenshot', '放大截图', 'Ampliar captura'),
      rows: [
        {
          title: t('Your agents, in person', '让智能体来到你身边', 'Seus agentes, em pessoa'),
          text: t('Use Codex CLI, Claude Code, OpenCode or T3 Code. Each conversation gets a character. When an agent needs an answer, it runs over to find you. Click to pick up the conversation.',
            '使用 Codex CLI、Claude Code、OpenCode 或 T3 Code，每段对话都有自己的角色。智能体需要你回复时，会跑过来找你。点一下就能回到对话。',
            'Use Codex CLI, Claude Code, OpenCode ou T3 Code. Cada conversa ganha um personagem. Quando precisa de uma resposta, o agente corre até você. Clique nele para retomar a conversa.'),
          views: [
            { name: t('Request', '等待回复', 'Pedido'), image: 'agent-request', alt: t('The OpenCode red panda brings a request for review.', '代表 OpenCode 的小熊猫跑来，请你确认一项请求。', 'O panda-vermelho do OpenCode vem pedir uma revisão.') },
            { name: t('Working', '工作中', 'Em ação'), image: 'agent-coding', alt: t('The red panda runs a command near the desk.', '小熊猫正在桌旁运行命令。', 'O panda-vermelho executa um comando perto da mesa.') },
            { name: t('Characters', '角色', 'Personagens'), image: 'agent-rules', alt: t('Choose characters for each agent app and model in Settings.', '在设置里为智能体应用和模型选择角色。', 'Escolha um personagem por app e modelo nas configurações.') },
          ],
          route: 'guides/agents', link: t('Connect an agent', '连接智能体', 'Conecte um agente'),
        },
        {
          title: t('Build a world with plugins', '用插件搭建新世界', 'Crie um mundo com plugins'),
          text: t('Start with a new icon or a theme. Add a piece of furniture, a working elevator or an entire place to explore. The office and the Moon are both plugins you can build on and share.',
            '从一枚图标或一套主题开始，也可以添加家具、能运行的电梯，甚至一整片可探索的新天地。办公室和月球都是插件，你可以在此基础上继续创作，与社区分享。',
            'Comece por um ícone ou tema. Adicione um móvel, um elevador que funciona ou um lugar inteiro para explorar. O escritório e a Lua são plugins que você pode ampliar e compartilhar.'),
          views: [
            { name: t('Office', '办公室', 'Escritório'), image: 'office', alt: t('Desks and a glass meeting room in the Office plugin.', '办公室插件中的办公桌和玻璃会议室。', 'Mesas e uma sala de reunião envidraçada no plugin Office.') },
            { name: t('Moon', '月球', 'Lua'), image: 'moon-outpost', alt: t('The lunar base and its rover under a bright Earth.', '月球基地和月球车上方是明亮的地球。', 'A base e o veículo lunar com a Terra brilhando ao fundo.') },
          ],
          route: 'guides/plugins', link: t('Build a plugin', '开发插件', 'Crie um plugin'),
        },
        {
          title: t('Your home, in sync', '和家中的设备同步', 'Sua casa em sincronia'),
          text: t('Imagine switching on your desk lamp and seeing the same warm light on the island. Ask your agent to build a plugin that connects your lights, 3D printer, smart fridge or air purifier.',
            '打开桌上的台灯，岛上也亮起同样温暖的灯光。让智能体帮你开发插件，把家里的灯、3D 打印机、智能冰箱或空气净化器连接到岛上。',
            'Imagine acender a luminária da sua mesa e ver a mesma luz na ilha. Peça ao seu agente um plugin para conectar as luzes, a impressora 3D, a geladeira inteligente ou o purificador de ar.'),
          views: [
            { name: t('Desk lamp', '台灯', 'Luminária'), image: 'lamp', alt: t('A lamp glows beside the computer on the island.', '小岛上，电脑旁的台灯亮着。', 'Uma luminária acesa ao lado do computador na ilha.') },
            { name: t('3D printer', '3D 打印机', 'Impressora 3D'), image: 'printer', alt: t('A 3D printer outside the harbour shop.', '港口商店外的 3D 打印机。', 'Uma impressora 3D do lado de fora da loja do porto.') },
          ],
          route: 'guides/plugins', link: t('Create an integration', '开发设备集成', 'Crie uma integração'),
        },
        {
          title: t('Down to the last button', '每个按钮，都由你决定', 'Até o último botão'),
          text: t('Change the shape of a button, replace the icons or rearrange the menus. Pick a theme from the marketplace or make your own with the fonts and colours you like.',
            '改变按钮形状，替换图标，重新布局菜单。可以从插件市场挑选主题，也可以用喜欢的字体和配色自己设计。',
            'Mude o formato dos botões, troque os ícones e reorganize os menus. Escolha um tema no mercado ou crie o seu com as fontes e cores que preferir.'),
          views: [
            { name: t('Classic', '经典', 'Clássico'), image: 'appearance-light', alt: t('Appearance settings with the stock Landside controls.', 'Landside 默认控件下的外观设置。', 'Configurações de aparência com os controles originais do Landside.') },
            { name: t('Neutral', '中性', 'Neutro'), image: 'neutral-light', alt: t('The same Appearance settings in the light Neutral UI theme.', '用 Neutral UI 浅色主题查看相同的外观设置。', 'As mesmas configurações com o tema claro do Neutral UI.') },
          ],
          route: 'marketplace', link: t('Browse the marketplace', '浏览插件市场', 'Explore o mercado'),
        },
      ],
    },
    source: {
      title: t('Landside is open source.', 'Landside 是开源的。', 'Landside é de código aberto.'),
      text: t(
        'See how a desk becomes a Linux workspace. Build your own plugin, fix a bug or send a pull request.',
        '看看一张书桌如何变成 Linux 工作区。你可以开发插件、修复问题，也可以提交拉取请求。',
        'Veja como uma mesa vira uma área de trabalho Linux. Crie um plugin, corrija um erro ou envie um pull request.',
      ),
      star: t('Star on GitHub', '在 GitHub 上加星', 'Dar uma estrela no GitHub'),
    },
    try: {
      island: t('The first desk outside the cottage on Landside.', 'Landside 小屋前的第一张电脑桌。', 'A primeira mesa ao lado da casa no Landside.'),
      title: t('Get Landside.', '开始使用 Landside。', 'Comece a usar.'),
      full: t('Linux desktop', 'Linux 桌面', 'Desktop Linux'),
      install: t('Run the full Wayland window manager on Ubuntu, Arch Linux or Omarchy. Keep your current desktop or boot straight into Landside.',
        '在 Ubuntu、Arch Linux 或 Omarchy 上运行完整的 Wayland 窗口管理器。可以保留原来的桌面，也可以开机直接进入 Landside。',
        'Use o gerenciador de janelas Wayland completo no Ubuntu, Arch Linux ou Omarchy. Mantenha seu desktop atual ou inicie direto no Landside.'),
      sentence: t('Explore a sample island for one session.', '在一次会话中探索示例小岛。', 'Explore uma ilha de exemplo por uma sessão.'),
      note: t('Progress ends when you leave. Launching Linux apps and managing windows require the full Linux version.',
        '退出后进度不会保留。启动 Linux 应用和管理窗口需要完整的 Linux 版本。',
        'O progresso termina ao sair. Para abrir apps Linux e gerenciar janelas, use a versão completa para Linux.'),
      builds: t('Build a trial', '构建体验版', 'Compile uma demo'),
    },
  }
}
