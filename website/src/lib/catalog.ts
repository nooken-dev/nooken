import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { photo, type Slide } from './media'
import { repository, translate, type Locale } from './site'
import { pluginCommand, zipInstructions } from './commands'
import { strFromU8, unzipSync } from 'fflate'
import { archive, sampleIds, type Sample } from './samples'
import { githubUrl } from './drafts'
import community from './community.json'

export const pluginIds = ['office', ...sampleIds, 'hermes', 'christmas', 'tailscale'] as const
export type PluginId = typeof pluginIds[number]
export const kinds = ['source', 'zip'] as const
export type Kind = typeof kinds[number]

const categories = {
  office: 'places', christmas: 'places', hermes: 'agents', tailscale: 'tools',
  'harbor-notes': 'tools', 'harbor-paint': 'themes', 'harbor-colors': 'themes',
} as const satisfies Record<PluginId, string>

export function categoryNames(locale: Locale) {
  const t = translate(locale)
  return {
    places: t('Places & props', '地点与物件', 'Lugares e objetos'),
    agents: t('Agents', '智能体', 'Agentes'),
    tools: t('Tools', '工具', 'Ferramentas'),
    themes: t('Themes', '主题', 'Temas'),
  }
}

interface CommunityPlugin {
  name: string
  repository: string
  category: keyof ReturnType<typeof categoryNames>
  description: { en: string } & Partial<Record<Locale, string>>
}

// Community links are reviewed in Git. Never run a remote manifest or infer an install command.
export function communityPlugins(locale: Locale, entries: CommunityPlugin[] = community) {
  return entries.map(entry => {
    const url = githubUrl(entry.repository)
    if (!url || !entry.name.trim() || !entry.description.en.trim() || !Object.hasOwn(categoryNames(locale), entry.category)) {
      throw new Error('Invalid community plugin: ' + entry.name)
    }
    return {
      name: entry.name, intro: entry.description[locale] || entry.description.en,
      category: entry.category, publisher: new URL(url).pathname.split('/')[1], url,
    }
  })
}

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
    source: t('Source', '源码', 'Código-fonte'),

    zip: t('Sample ZIP', '示例 ZIP', 'Exemplo ZIP'),
    external: t('Community', '社区', 'Comunidade'),
    publisher: t('Publisher', '发布者', 'Publicador'),
    categories: t('Categories', '分类', 'Categorias'),
    reset: t('Clear filters', '清除筛选', 'Limpar filtros'),
    sort: t('Sort plugins', '排序', 'Ordenar plugins'),
    featured: t('Featured', '精选', 'Destaques'),
    filters: t('Filters', '筛选', 'Filtros'),
    more: t('Show more', '显示更多', 'Mostrar mais'),
    pluginCount: t('Plugins', '插件', 'Plugins'),
    intro: t('Find plugins for your island, from new places to everyday tools.', '为小岛挑选插件，探索新地点和实用工具。', 'Encontre plugins para a ilha, de novos lugares a ferramentas do dia a dia.'),
    search: t('Search plugins or publishers', '搜索插件或发布者', 'Buscar plugins ou publicadores'),
    empty: t('No matching plugins. Try another name or filter.', '没有匹配的插件。请更换名称或筛选条件。', 'Nenhum plugin encontrado. Tente outro nome ou filtro.'),
    details: t('Plugin details', '插件详情', 'Detalhes do plugin'),
    install: t('Install and run', '安装与运行', 'Instalar e executar'),
    permissions: t('Manifest permissions', '清单权限', 'Permissões do manifesto'),
    none: t('None listed', '未列出权限', 'Nenhuma listada'),
    type: t('Package type', '包类型', 'Tipo de pacote'),
    submit: t('Submit a plugin', '提交插件', 'Enviar um plugin'),
    demo: t('Local draft', '本地草稿', 'Rascunho local'),
    explanation: t('See how your plugin will look. Drafts stay in this browser under your chosen name. No GitHub sign-in is required.', '本地预览仅保存在此浏览器中，使用所选用户名查看草稿。无需登录 GitHub。', 'Veja como ficará seu plugin. Os rascunhos ficam neste navegador com o nome escolhido. Não é necessário entrar no GitHub.'),
    nickname: t('Draft profile', '草稿用户名', 'Perfil local'),
    signIn: t('Open drafts', '打开草稿', 'Abrir rascunhos'),
    signOut: t('Switch profile', '切换用户', 'Trocar perfil'),
    name: t('Plugin name', '插件名称', 'Nome do plugin'),
    url: t('GitHub repository URL', 'GitHub 仓库网址', 'URL do repositório GitHub'),
    urlHelp: t('Use https://github.com/owner/repository without extra paths or query parameters.', '格式为 https://github.com/owner/repository，请勿附加路径或查询参数。', 'Use https://github.com/owner/repository sem caminhos ou parâmetros adicionais.'),
    description: t('Short description', '简短说明', 'Descrição curta'),
    save: t('Save local draft', '保存本地草稿', 'Salvar rascunho local'),
    list: t('My drafts', '我的草稿', 'Meus rascunhos'),
    remove: t('Delete draft', '删除草稿', 'Excluir rascunho'),
    noDrafts: t('No drafts for this account yet.', '此账号下还没有草稿。', 'Ainda não há rascunhos nesta conta.'),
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
  }
  const palette = (mode: 'light' | 'dark'): Slide => ({
    type: 'description',
    title: mode === 'light' ? t('Light palette', '浅色调色板', 'Paleta clara') : t('Dark palette', '深色调色板', 'Paleta escura'),
    caption: t('Color samples from the package manifest.', '取自插件清单的颜色样本。', 'Amostras de cores do manifesto do pacote.'),
    colors: Object.values((m.host_theme?.colors ?? m.colors ?? m.color_overrides?.['example.harbor-notes'])?.[mode] ?? {}).slice(0, 10),
  })
  const items: Record<PluginId, [string, string, Slide[]]> = {
    'harbor-notes': [
      t('Place a letter buoy on the island.', '在岛上摆放一个信件浮标。', 'Coloque uma boia de correio na ilha.'),
      t('Enable the sample, open Pockets → Add-ons and place Harbor marker nearby. Look for the sealed envelope below the lantern.',
        '启用示例包后，打开口袋 → 扩展，将港口标记放在附近。浮标的灯下有一封带火漆印的信。',
        'Ative o exemplo, abra Bolsos → Complementos e coloque o marcador de porto por perto. Procure o envelope com lacre sob a lanterna.'),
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
    tailscale: [
      t('Wear a pendant with controls for your local tailnet.', '戴上挂件，管理本机的 tailnet。', 'Use um pingente para controlar sua tailnet local.'),
      t('This extension uses the computer’s existing Tailscale client and account. Check your current connection before changing it, especially during a remote session.',
        '扩展使用电脑上已有的 Tailscale 客户端和账号。更改连接前请先核对当前状态，尤其是在远程会话中。',
        'A extensão usa o cliente e a conta Tailscale existentes no computador. Verifique a conexão antes de alterá-la, especialmente em uma sessão remota.'),
      [{type:'description', title:t('Local client', '本机客户端', 'Cliente local'),caption:t('The pendant reflects your real Tailscale connection. Sign in on the host first.', '挂件显示真实的 Tailscale 连接状态。请先在主机登录。', 'O pingente reflete a conexão real do Tailscale. Entre primeiro no computador.') }],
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
  const name = id === 'christmas' ? t('Christmas in Nooken', 'Nooken 的圣诞节', 'Natal em Nooken')
    : id === 'office' ? t(m.name, '办公室', 'Escritório') : m.name
  const description: Slide = { type:'description', title:name, caption:detail }
  return {
    id, name, kind, category: categories[id], intro, detail, how:how[kind], version:m.version, permissions:m.permissions ?? [],
    source: repository + (id === 'harbor-notes' || id === 'harbor-colors'
      ? '/tree/main/game/assets/art/samples/addons' : '/tree/main/plugins/' + id), manifest:m.id,
    command:pluginCommand(id), slides:[...slides, description],
  }
}
