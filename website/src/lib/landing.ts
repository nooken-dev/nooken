// Words for the landing page, in English, Simplified Chinese and Portuguese.
// Every claim maps to a control documented in README.md or the guides.
import { translate, type Locale } from './site'

export const lights = ['day', 'sunset', 'night'] as const
export type Light = typeof lights[number]

export interface Key { key: string; label: string; media?: never }
export interface Tile { key?: string; label: string; image?: string; video?: string; alt?: string }

export function landing(locale: Locale) {
  const t = translate(locale)
  return {
    hero: {
      lines: [t('work on', '在海岛上', 'trabalhe'), t('an island.', '工作。', 'numa ilha.')],
      sentence: t(
        'Puffin Bay is a cozy 3D game that is also your Linux desktop. Real apps open at desks you build by the sea.',
        'Puffin Bay 是一款温馨的 3D 游戏，同时也是你的 Linux 桌面。在海边亲手搭起书桌，真实的应用就在桌上打开。',
        'Puffin Bay é um jogo 3D aconchegante que também é seu desktop Linux. Aplicativos de verdade abrem nas mesas que você monta à beira-mar.'),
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
