// Words for the landing page, in English, Simplified Chinese and Portuguese.
// Every claim maps to a control documented in README.md or the guides.
import { translate, type Locale } from './site'

export const lights = ['day', 'sunset', 'night'] as const
export type Light = typeof lights[number]

export interface Tile { key?: string; label: string; image?: string; video?: string; alt?: string }

export function landing(locale: Locale) {
  const t = translate(locale)
  return {
    hero: {
      lines: [t('build', '搭建', 'construa'), t('your world.', '你的世界。', 'seu mundo.')],
      sentence: t(
        'Trade the flat terminal and the AI chat window for a 3D world you build yourself. Every app you already use still runs inside it.',
        '告别扁平的终端和 AI 聊天窗口，换成一个由你亲手搭建的 3D 世界。你现在用的每一个应用，照样在里面运行。',
        'Troque o terminal sem graça e a janela de chat de IA por um mundo 3D construído por você. Todos os apps que você já usa continuam rodando lá dentro.'),
      photo: t('Your character beside a desk and computer outside the turquoise cottage.', '你的角色站在蓝绿色小屋外的书桌和电脑旁。', 'Seu personagem ao lado de uma mesa com computador diante da casa turquesa.'),
      night: t('The same desk at night, with the cottage windows lit.', '夜晚的同一张书桌，小屋的窗户亮着灯。', 'A mesma mesa à noite, com as janelas da casa acesas.'),
    },
    light: {
      lead: t('work by', '工作时段：', 'trabalhe de'),
      words: { day: t('day.', '白天。', 'dia.'), sunset: t('sunset.', '黄昏。', 'tardinha.'), night: t('night.', '夜晚。', 'noite.') } as Record<Light, string>,
      names: { day: t('Day', '白天', 'Dia'), sunset: t('Sunset', '黄昏', 'Pôr do sol'), night: t('Night', '夜晚', 'Noite') } as Record<Light, string>,
      sentence: t(
        'Set the island’s light in Settings or in game.toml. Your apps keep running while the sun goes down.',
        '在设置或 game.toml 中切换小岛的光照。太阳落山时，你的应用照常运行。',
        'Escolha a luz da ilha nas Configurações ou no game.toml. Seus aplicativos continuam abertos enquanto o sol se põe.'),
      label: t('Island light', '小岛光照', 'Luz da ilha'),
      captions: {
        day: t('Midday on the island, captured in the game.', '游戏中实拍：小岛的正午。', 'Meio-dia na ilha, capturado no jogo.'),
        sunset: t('Sunset on the island, captured in the game.', '游戏中实拍：小岛的黄昏。', 'Pôr do sol na ilha, capturado no jogo.'),
        night: t('Night on the island, captured in the game.', '游戏中实拍：小岛的夜晚。', 'Noite na ilha, capturada no jogo.'),
      } as Record<Light, string>,
    },
    story: {
      chapters: [
        [t('build the place you work.', '搭建你工作的地方。', 'construa onde você trabalha.'),
         t('Lay paths, raise a cottage, put your desk by the water. Press B and the whole island is yours to shape.', '铺小路、盖小屋，把书桌放在水边。按 B，整座小岛任你塑造。', 'Abra caminhos, levante uma casa, ponha sua mesa perto da água. Pressione B e a ilha inteira é sua para moldar.')],
        [t('every app comes with you.', '所有应用随你而来。', 'todos os apps vêm junto.'),
         t('Your browser, editor and terminal open on screens inside the world on Linux. Nothing to switch, nothing to relearn.', '在 Linux 上，浏览器、编辑器和终端都在世界里的屏幕上打开。无需切换，无需重学。', 'No Linux, navegador, editor e terminal abrem em telas dentro do mundo. Nada para trocar, nada para reaprender.')],
        [t('real apps, real work.', '真实的应用，真实的工作。', 'apps de verdade, trabalho de verdade.'),
         t('Firefox, T3 Code, Codex and a terminal run side by side as windows on the island. F8 lines them up; Ctrl + Alt + K finds any of them.', 'Firefox、T3 Code、Codex 和终端作为窗口在小岛上并排运行。F8 把它们排好，Ctrl + Alt + K 随时找到任意一个。', 'Firefox, T3 Code, Codex e um terminal rodam lado a lado como janelas na ilha. F8 organiza tudo; Ctrl + Alt + K encontra qualquer uma.')],
        [t('your AI walks beside you.', 'AI 就在你身边。', 'sua IA anda ao seu lado.'),
         t('Not a chat box. Press Ctrl + J and Pip the otter takes the task, carries the work to a desk and comes to find you when a decision is due.', '不再是聊天框。按 Ctrl + J，水獭 Pip 接下任务，把工作搬到桌上，需要你做决定时会来找你。', 'Nada de caixa de chat. Pressione Ctrl + J e a lontra Pip pega a tarefa, leva o trabalho até uma mesa e vem te chamar quando precisa de uma decisão.')],
        [t('it keeps your hours.', '它与你同作息。', 'ela segue seu horário.'),
         t('The sun sets, the lamps come on and your work keeps running. This is how using a computer should feel.', '太阳落山，灯火亮起，你的工作照常进行。使用电脑本该是这种感觉。', 'O sol se põe, as luzes acendem e seu trabalho continua. É assim que usar um computador deveria ser.')],
      ] as [string, string][],
      desktop: [
        t('Calculator, Firefox and a terminal open as windows outside Shell Cottage, captured in the game.', '游戏实拍：计算器、Firefox 和终端作为窗口在贝壳小屋外打开。', 'Calculadora, Firefox e um terminal abertos como janelas diante da Shell Cottage, capturados no jogo.'),
        t('The launcher listing Firefox, Chrome, T3 Code, Codex CLI and OpenCode, captured in the game.', '游戏实拍：启动器列出 Firefox、Chrome、T3 Code、Codex CLI 和 OpenCode。', 'O lançador com Firefox, Chrome, T3 Code, Codex CLI e OpenCode, capturado no jogo.'),
        t('Quick find listing every running window by desk and corner, captured in the game.', '游戏实拍：快速查找按书桌和工作区列出所有运行中的窗口。', 'A busca rápida lista cada janela aberta por mesa e canto, capturada no jogo.'),
      ],
      hint: t('Drag to look around. Scroll to fly.', '拖动环顾四周，滚动即可飞行。', 'Arraste para olhar em volta. Role para voar.'),
      loading: t('Loading the island', '正在载入小岛', 'Carregando a ilha'),
      caption: t('The starter island, rendered live from the game’s own 3D models.', '初始小岛，由游戏自己的 3D 模型实时渲染。', 'A ilha inicial, renderizada ao vivo com os modelos 3D do próprio jogo.'),
    },
    steps: [
      [t('first, build a desk.', '先搭一张书桌。', 'primeiro, monte a mesa.'),
       t('Press B for Builder. Put a desk by the water, or drop in a furnished room and walk inside.', '按 B 打开建造。把书桌放在水边，或直接放一间带家具的房间走进去。', 'Pressione B para construir. Ponha a mesa perto da água ou uma sala mobiliada e entre nela.')],
      [t('then sit at the computer.', '然后坐到电脑前。', 'depois, sente ao computador.'),
       t('Press M to give a project its own work corner and link a folder on this computer.', '按 M 为项目设一个工作区，并关联本机上的文件夹。', 'Pressione M para dar ao projeto um espaço de trabalho e vincular uma pasta deste computador.')],
      [t('your apps open here.', '应用就在这里打开。', 'os apps abrem aqui.'),
       t('On Linux, Ctrl + Alt + A launches installed apps such as Firefox as windows on the island. F8 shows them all.', '在 Linux 上，按 Ctrl + Alt + A 把 Firefox 等已安装的应用作为窗口在小岛上打开，按 F8 查看全部窗口。', 'No Linux, Ctrl + Alt + A abre aplicativos instalados, como o Firefox, em janelas na ilha. F8 mostra todas.')],
      [t('pip works while you walk.', '你散步，Pip 干活。', 'o pip trabalha enquanto você passeia.'),
       t('Ctrl + J sends Pip a task through the Codex CLI. The otter carries folders to a desk and comes to find you when a decision is due.', '按 Ctrl + J 通过 Codex CLI 给 Pip 派任务。水獭会把文件夹搬到桌上，需要你做决定时会来找你。', 'Ctrl + J envia uma tarefa ao Pip pela CLI do Codex. A lontra leva pastas até a mesa e vem te chamar quando precisa de uma decisão.')],
    ] as [string, string][],
    keys: {
      title: t('keys', '按键', 'teclas'),
      hint: t('Press one on your keyboard', '在键盘上按一下试试', 'Aperte uma no teclado'),
      tiles: [
        { key: 'B', label: t('Build', '建造', 'Construir') },
        { key: 'Tab', label: t('Phone', '手机', 'Telefone') },
        { image: 'build', video: 'build', label: t('Builder', '建造模式', 'Construtor'), alt: t('A furnished room placed in Builder.', '在建造模式中放置带家具的房间。', 'Uma sala mobiliada posta no construtor.') },
        { key: 'M', label: t('Work corners', '工作区', 'Espaços') },
        { key: 'F8', label: t('Windows', '窗口', 'Janelas') },
        { image: 'app-library', label: t('All apps', '全部应用', 'Todos os apps'), alt: t('The All apps picker listing installed Linux apps.', '列出已安装 Linux 应用的“全部应用”面板。', 'O seletor Todos os apps com aplicativos Linux instalados.') },
        { key: 'H', label: t('Watch', '手表', 'Relógio') },
        { key: 'V', label: t('Headset', '头显', 'Visor') },
        { key: 'I', label: t('Pockets', '口袋', 'Bolsos') },
        { image: 'radio_jazz', label: t('Cove Radio', 'Cove 电台', 'Rádio Cove'), alt: t('Cove Radio playing on the island with a puffin record sleeve.', '小岛上播放的 Cove 电台，唱片封套上是一只海鹦。', 'A Rádio Cove tocando na ilha, com uma capa de disco de papagaio-do-mar.') },
        { key: 'C', label: t('Camera', '拍照', 'Câmera') },
        { key: 'T', label: t('Travel', '旅行', 'Viajar') },
        { key: 'Ctrl J', label: t('Pip', 'Pip', 'Pip') },
        { image: 'office-studio', label: t('Office', '办公室', 'Escritório'), alt: t('The Office plugin’s studio floor with a screening room.', 'Office 插件的工作室楼层与放映室。', 'O andar de estúdios do plugin Office, com sala de projeção.') },
        { key: 'E', label: t('Use', '使用', 'Usar') },
        { key: 'Esc', label: t('Back', '返回', 'Voltar') },
      ] as Tile[],
    },
    try: {
      lines: [t('try the island', '先上岛', 'prove a ilha'), t('first.', '看看。', 'antes.')],
      sentence: t('Get a taste of the game without leaving your computer.', '无需离开你的电脑，先尝尝游戏的味道。', 'Prove o jogo sem sair do seu computador.'),
      note: t(
        'The trials open a sample island for one session. Apps, windows and the Linux desktop show “For the full version, run on Linux.”',
        '体验版会打开一座示例小岛，进度只保留在本次会话。应用、窗口和 Linux 桌面功能会提示“完整版请在 Linux 上运行”。',
        'As demos abrem uma ilha de exemplo por uma sessão. Apps, janelas e o desktop Linux mostram “For the full version, run on Linux.”'),
      offline: t('Downloads are not hosted yet, so these lead to the build guides.', '下载文件尚未上线，按钮会带你到构建指南。', 'Os downloads ainda não estão hospedados; os botões levam aos guias de compilação.'),
    },
    lineup: {
      plugins: t('Plugins', '插件', 'Plugins'),
      guides: t('Guides', '指南', 'Guias'),
      all: t('Open the marketplace', '打开插件市场', 'Abrir o mercado'),
    },
    footer: {
      lines: [t('come to', '来岛上', 'venha para'), t('the island.', '坐坐。', 'a ilha.')],
    },
  }
}
