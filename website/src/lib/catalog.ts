import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { clip, photo, type Slide } from './media'
import { repository, translate, type Locale } from './site'
import { pluginCommand, zipInstructions } from './commands'
import { strFromU8, unzipSync } from 'fflate'
import { archive, sampleIds, type Sample } from './samples'

export const pluginIds = ['office', 'phone', ...sampleIds, 'hermes', 'christmas', 'snapmaker', 'tailscale'] as const
export type PluginId = typeof pluginIds[number]
export const kinds = ['source', 'bundled', 'zip'] as const
export type Kind = typeof kinds[number]

type Palette = { light: Record<string, string>; dark: Record<string, string> }
interface Manifest {
  id: string
  name: string
  version: string
  permissions?: string[]
  host_theme?: { colors: Palette }
  colors?: Palette
  color_overrides?: Record<string, Palette>
}

export function kindOf(id: PluginId): Kind {
  if (id === 'phone') return 'bundled'
  return sampleIds.some(sample => sample === id) ? 'zip' : 'source'
}

// Only the manifest metadata and the localized copy go into the static pages.
const manifests = new Map(pluginIds.map(id => {
  const raw = kindOf(id) === 'zip'
    ? strFromU8(unzipSync(archive(id as Sample), { filter: item => item.name === 'plugin.json' })['plugin.json'])
    : readFileSync(resolve('../plugins', id, 'manifest.json'), 'utf8')
  const data: Manifest = JSON.parse(raw)
  return [id, data] as const
}))

export function marketText(locale: Locale) {
  const t = translate(locale)
  return {
    all: t('All plugins', '全部插件', 'Todos os plugins'),
    source: t('Source extensions', '源码扩展', 'Extensões de código'),
    bundled: t('Bundled', '内置插件', 'Incluídos'),
    zip: t('Sample ZIPs', '示例 ZIP', 'ZIPs de exemplo'),
    intro: t('Browse first-party extensions and sample themes. Check how each one installs before you start.', '浏览第一方扩展和示例主题。开始前请确认各自的安装方式。', 'Explore extensões do projeto e temas de exemplo. Confira como instalar cada um antes de começar.'),
    search: t('Search plugins', '搜索插件', 'Pesquisar plugins'),
    empty: t('No matching plugins. Try another name or filter.', '没有匹配的插件。请更换名称或筛选条件。', 'Nenhum plugin encontrado. Tente outro nome ou filtro.'),
    details: t('Plugin details', '插件详情', 'Detalhes do plugin'),
    install: t('Install and run', '安装与运行', 'Instalar e executar'),
    permissions: t('Manifest permissions', '清单权限', 'Permissões do manifesto'),
    none: t('None listed', '未列出权限', 'Nenhuma listada'),
    type: t('Package type', '包类型', 'Tipo de pacote'),
    submit: t('Submit a plugin', '提交插件', 'Enviar um plugin'),
    demo: t('Local demo', '本地演示', 'Demonstração local'),
    explanation: t('Sign in with a nickname to try submissions. Your drafts appear in the catalog for this demo sign-in and stay in this browser.', '使用昵称体验提交流程。登录此演示账号后，草稿会出现在目录中，数据仅保存在当前浏览器。', 'Entre com um apelido para testar o envio. Seus rascunhos aparecem no catálogo durante a sessão de demonstração e ficam neste navegador.'),
    nickname: t('Nickname', '昵称', 'Apelido'),
    signIn: t('Demo sign-in', '模拟登录', 'Entrar na demonstração'),
    signOut: t('Sign out', '退出', 'Sair'),
    name: t('Plugin name', '插件名称', 'Nome do plugin'),
    url: t('GitHub repository URL', 'GitHub 仓库网址', 'URL do repositório GitHub'),
    urlHelp: t('Use https://github.com/owner/repository without extra paths or query parameters.', '格式为 https://github.com/owner/repository，请勿附加路径或查询参数。', 'Use https://github.com/owner/repository sem caminhos ou parâmetros adicionais.'),
    description: t('Short description', '简短说明', 'Descrição curta'),
    save: t('Save local draft', '保存本地草稿', 'Salvar rascunho local'),
    list: t('My drafts', '我的草稿', 'Meus rascunhos'),
    remove: t('Delete draft', '删除草稿', 'Excluir rascunho'),
    noDrafts: t('No drafts for this nickname yet.', '此昵称下还没有草稿。', 'Ainda não há rascunhos com este apelido.'),
    saved: t('Draft saved on this device.', '草稿已保存在本机。', 'Rascunho salvo neste dispositivo.'),
    deleted: t('Draft deleted.', '草稿已删除。', 'Rascunho excluído.'),
    invalid: t('Enter a valid GitHub repository URL.', '请输入有效的 GitHub 仓库网址。', 'Insira uma URL válida de repositório GitHub.'),
    required: t('Fill in all fields.', '请填写所有字段。', 'Preencha todos os campos.'),
    storage: t('Browser storage is unavailable. Allow site storage to save drafts.', '浏览器存储不可用。请允许本站存储数据以保存草稿。', 'O armazenamento do navegador está indisponível. Permita o armazenamento para salvar rascunhos.'),
    noJs: t('Enable JavaScript to filter the catalog and try local submissions.', '请开启 JavaScript 来筛选目录和体验本地提交。', 'Ative o JavaScript para filtrar o catálogo e testar envios locais.'),
  }
}

export function plugin(id: PluginId, locale: Locale) {
  const m = manifests.get(id)!
  const t = translate(locale)
  const kind = kindOf(id)
  const how = {
    source: t('From a configured Linux checkout, run the command below to build and launch with this optional extension selected. Add other IDs separated by commas to keep them. Check Settings → Integrations → Plugins. The source ZIP is for builds only.',
      '在已配置的 Linux 仓库根目录执行下方命令，构建并启动包含该可选扩展的游戏。要同时保留其他扩展，请用逗号分隔 ID。在设置 → 集成 → 插件中检查。源码 ZIP 仅用于构建。',
      'Na raiz do projeto Linux configurado, execute o comando para compilar e iniciar com esta extensão opcional. Inclua outros IDs separados por vírgulas para mantê-los. Confira em Configurações → Integrações → Plugins. O ZIP de código serve apenas para compilar.'),
    zip: zipInstructions(locale),
    bundled: t('Phone ships with the core game. From a configured Linux checkout, launch normally. Enable Phone in Settings → Integrations → Plugins, then press Tab on the island.',
      '手机随核心游戏提供。在已配置的 Linux 仓库根目录正常启动。在设置 → 集成 → 插件中启用手机，然后在岛上按 Tab。',
      'O telefone acompanha o jogo básico. Na raiz do projeto Linux configurado, inicie normalmente. Ative o telefone em Configurações → Integrações → Plugins e pressione Tab na ilha.'),
  }
  const palette = (mode: 'light' | 'dark'): Slide => ({
    type: 'description',
    title: mode === 'light' ? t('Light palette', '浅色调色板', 'Paleta clara') : t('Dark palette', '深色调色板', 'Paleta escura'),
    caption: t('Color samples from the package manifest.', '取自插件清单的颜色样本。', 'Amostras de cores do manifesto do pacote.'),
    colors: Object.values((m.host_theme?.colors ?? m.colors ?? m.color_overrides?.['example.harbor-notes'])?.[mode] ?? {}).slice(0, 10),
  })
  const items: Record<PluginId, [string, string, Slide[]]> = {
    'harbor-notes': [
      t('Place a simple harbor marker on the island.', '在岛上摆放一个简单的港口标记。', 'Coloque um marcador de porto na ilha.'),
      t('Try this small model package first. After enabling it, open Phone → Island → Add-ons and place Harbor marker nearby. The marker is a temporary triangle used to test model placement.',
        '这是一个小型模型示例包。启用后打开手机 → 小岛 → 扩展，将港口标记放在附近。它是用于测试摆放功能的临时三角形。',
        'Comece com este pequeno pacote. Após ativá-lo, abra Telefone → Ilha → Complementos e coloque o marcador por perto. Ele é um triângulo temporário usado para testar o posicionamento.'),
      [palette('light'), palette('dark')],
    ],
    'harbor-colors': [
      t('Change the palette of Harbor Notes.', '更换 Harbor Notes 的配色。', 'Troque a paleta do Harbor Notes.'),
      t('Enable Harbor Notes first. This companion package uses theme_overrides to recolor that plugin in both appearances.',
        '请先启用 Harbor Notes。这个配套包使用 theme_overrides 更改该插件的浅色和深色外观。',
        'Ative o Harbor Notes primeiro. Este pacote usa theme_overrides para modificar as cores desse plugin nos dois modos.'),
      [palette('light'), palette('dark')],
    ],
    office: [
      t('Visit two floors of studios, desks and meeting rooms.', '探索两层楼的工作室、办公桌和会议室。', 'Visite dois andares de estúdios, mesas e salas de reunião.'),
      t('Choose Office in Travel. Take the elevator to the studio and open Builder for office furniture. Disabling Office returns you to the island and keeps the saved floors.',
        '在旅行中选择办公室。坐电梯前往工作室，打开建造菜单挑选办公家具。禁用后会返回小岛，已保存的楼层仍保留。',
        'Escolha Escritório em Viagens. Pegue o elevador até o estúdio e abra o construtor para ver os móveis. Desativar a extensão leva você à ilha e preserva os andares salvos.'),
      [photo('office-reception', t('Reception and open workstations looking out on the waterfront.', '面向滨水区的接待台和开放办公区。', 'Recepção e estações de trabalho abertas com vista para a orla.')), photo('office-studio', t('The studio floor with its screening room and project tables.', '工作室楼层的放映室和项目桌。', 'O andar do estúdio com sala de projeção e mesas de projeto.'))],
    ],
    phone: [
      t('Take photos, read updates and tune in to Cove Radio.', '拍照、阅读动态，收听海湾电台。', 'Tire fotos, veja novidades e sintonize a Cove Radio.'),
      t('Open the music strip to choose a station. Pick a record for your stereo or hang the sleeve on a wall.',
        '打开音乐栏选择电台。把唱片放到音响上播放，或把封套挂到墙上。',
        'Abra a faixa de música para escolher uma estação. Leve um disco para a vitrola ou pendure a capa na parede.'),
      [photo('radio_jazz', t('Cove Radio on the Blue Moon station.', '海湾电台中的 Blue Moon 频道。', 'Cove Radio na estação Blue Moon.')), clip('radio', 'radio_jazz', t('Opening the phone and switching tracks inside a furnished studio.', '在布置好的工作室中打开手机并切换曲目。', 'Abertura do telefone e troca de faixa em um estúdio mobiliado.'))],
    ],
    hermes: [
      t('Follow a local Hermes session through an island visitor.', '通过岛上的访客关注本地 Hermes 会话。', 'Acompanhe uma sessão local do Hermes com uma visitante da ilha.'),
      t('Install Hermes with webapp support in Linux or WSL. This extension can start the gateway and open its dashboard. Enable the local observer to see activity. Closing the game leaves Hermes sessions running.',
        '在 Linux 或 WSL 中安装支持 webapp 的 Hermes。扩展可启动网关并打开仪表板。启用本地观察器以显示活动。关闭游戏后 Hermes 会话会继续运行。',
        'Instale o Hermes com suporte a webapp no Linux ou WSL. A extensão pode iniciar o gateway e abrir o painel. Ative o observador local para ver as atividades. As sessões continuam ao sair do jogo.'),
      [photo('hermes-idle', t('Hermes waiting on the island.', '岛上等待中的 Hermes。', 'Hermes aguardando na ilha.')), photo('hermes-working', t('Hermes working on a request.', 'Hermes 正在处理请求。', 'Hermes atendendo a um pedido.'))],
    ],
    christmas: [
      t('Build a winter village with 24 seasonal pieces.', '用 24 件节日装饰搭建冬日村庄。', 'Monte uma vila de inverno com 24 peças sazonais.'),
      t('Open Christmas in Builder. Start from a village square, furnish the alpine lodge or place fireworks outdoors.',
        '打开建造菜单中的圣诞节分类。从村庄广场开始，布置高山木屋，或在户外摆放烟花。',
        'Abra Natal no construtor. Comece pela praça da vila, decore o chalé ou coloque fogos de artifício ao ar livre.'),
      [photo('christmas', t('Builder miniatures for winter homes, decorations and layouts.', '建造菜单中的冬季住宅、装饰与布局缩略图。', 'Miniaturas de casas, enfeites e conjuntos de inverno.'))],
    ],
    snapmaker: [
      t('Check printer status and preview meshes and toolpaths.', '查看打印机状态，预览网格和刀具路径。', 'Veja o estado da impressora e visualize malhas e trajetórias.'),
      t('Pair a Moonraker printer to show its status on the island. Open STL, OBJ or 3MF files and inspect deposited filament in G-code.',
        '配对 Moonraker 打印机可在岛上查看状态。打开 STL、OBJ 或 3MF，并检查 G-code 中的挤出轨迹。',
        'Conecte uma impressora Moonraker para ver o estado na ilha. Abra arquivos STL, OBJ ou 3MF e examine o filamento depositado no G-code.'),
      [photo('printer-portrait', t('The in-game printer model.', '游戏中的打印机模型。', 'Modelo da impressora no jogo.')), photo('printer-camera', t('Preview of the print bed in the island guide.', '小岛指南中的打印平台预览。', 'Prévia da mesa de impressão no guia da ilha.'))],
    ],
    tailscale: [
      t('Wear a pendant with controls for your local tailnet.', '戴上挂件，管理本机的 tailnet。', 'Use um pingente para controlar sua tailnet local.'),
      t('This extension uses the computer’s existing Tailscale client and account. Check your current connection before changing it, especially during a remote session.',
        '扩展使用电脑上已有的 Tailscale 客户端和账号。更改连接前请先核对当前状态，尤其是在远程会话中。',
        'A extensão usa o cliente e a conta Tailscale existentes no computador. Verifique a conexão antes de alterá-la, especialmente em uma sessão remota.'),
      [{type:'description', title:t('Local client', '本机客户端', 'Cliente local'),caption:t('The pendant reflects your real Tailscale connection. Sign in on the host first.', '挂件显示真实的 Tailscale 连接状态。请先在主机登录。', 'O pingente reflete a conexão real do Tailscale. Entre primeiro no computador.') }],
    ],
    breakwater: [
      t('Give island menus a nautical chart style.', '让小岛菜单呈现航海图风格。', 'Dê aos menus o estilo de uma carta náutica.'),
      t('This sample changes the interface layout, icons, colors and type. Disable it in Plugins to return to the stock design.',
        '示例会修改界面布局、图标、颜色和字体。在插件设置中禁用即可还原。',
        'Este exemplo altera a disposição da interface, os ícones, as cores e a tipografia. Desative-o em Plugins para voltar ao estilo original.'),
      [palette('light'), palette('dark')],
    ],
    'harbor-paint': [
      t('Use larger labels and more visible keyboard focus.', '放大标签，让键盘焦点更醒目。', 'Aumente os rótulos e o destaque do foco no teclado.'),
      t('Harbor Paint adjusts common Paint colors and spacing in both appearances. Review its manifest before applying it to shared controls.',
        'Harbor Paint 会调整两种外观下的通用 Paint 颜色与间距。应用到共享控件之前请查看清单。',
        'Harbor Paint ajusta as cores e os espaços dos controles Paint nos dois modos. Revise o manifesto antes de aplicar o tema aos controles compartilhados.'),
      [palette('light'), palette('dark')],
    ],
  }
  const [intro, detail, slides] = items[id]
  const name = id === 'christmas' ? t(m.name, 'Puffin Bay 的圣诞节', 'Natal em Puffin Bay')
    : id === 'phone' ? t(m.name, '手机', 'Telefone') : id === 'office' ? t(m.name, '办公室', 'Escritório') : m.name
  const description: Slide = { type:'description', title:name, caption:detail }
  return {
    id, name, kind, intro, detail, how:how[kind], version:m.version, permissions:m.permissions ?? [],
    source: repository + (id === 'harbor-notes' || id === 'harbor-colors'
      ? '/tree/main/game/assets/art/samples/addons' : '/tree/main/plugins/' + id), manifest:m.id,
    command:pluginCommand(id), slides:[...slides, description],
  }
}
