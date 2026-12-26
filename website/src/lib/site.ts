export const languages = { en: 'English', zh: '简体中文', pt: 'Português' } as const
export type Locale = keyof typeof languages
export const locales = Object.keys(languages) as Locale[]
export const translate = (locale: Locale) => (en: string, zh: string, pt: string) => ({ en, zh, pt })[locale]

export function pathFor(locale: Locale, route = '') {
  return [locale === 'en' ? '' : locale, route].filter(Boolean).join('/')
}
export function url(path: string, base = import.meta.env.BASE_URL) {
  return `${base.replace(/\/+$/, '')}/${path.replace(/^\/+/, '')}`
}
export function href(locale: Locale, route = '', base = import.meta.env.BASE_URL) {
  const path = pathFor(locale, route)
  return url(path ? path + '/' : '', base)
}
export const repository = 'https://github.com/milewski/puffin-bay'
export function githubStars(count?: string) {
  if (!count || !/^\d+$/.test(count)) return
  const number = Number(count)
  if (!Number.isSafeInteger(number)) return
  return {
    number,
    label: new Intl.NumberFormat('en', { notation: 'compact', maximumFractionDigits: 1 }).format(number).toLowerCase(),
  }
}
export const docsUrl = (path: string) => repository + '/blob/main/' + path

export const artifacts = {
  windows: 'trial/windows/Landside-Trial.exe',
  mac: 'trial/mac/Landside-Trial.zip',
  web: 'trial/web/island.html',
} as const
export type Platform = keyof typeof artifacts
// Downloads come from this site's trial/ folder, or from a separate HTTPS host when
// PUBLIC_TRIAL_DOWNLOAD_BASE is set (for example a release bucket). Without either the
// buttons lead to the build guides, so the site never links to a file that is not there.
export const trialHost = externalLink(import.meta.env.PUBLIC_TRIAL_DOWNLOAD_BASE)
export const trials = import.meta.env.PUBLIC_PUFFIN_TRIALS === '1' || !!trialHost
export function trialFile(path: string, host = trialHost) {
  return host ? new URL(path, host.endsWith('/') ? host : host + '/').href : url(path)
}
export function trialUrl(locale: Locale, platform: Platform, enabled = trials, host = trialHost) {
  if (platform === 'web') return href(locale, 'play')
  return enabled ? trialFile(artifacts[platform], host) : href(locale, 'guides/' + platform)
}

export function externalLink(value?: string) {
  if (!value) return
  try {
    const link = new URL(value)
    if (link.protocol === 'https:' && !link.username && !link.password) return link.href
  } catch {
    // Incomplete deployment settings leave the destination unavailable.
  }
}

export function siteOrigin(value = import.meta.env.PUBLIC_SITE_URL) {
  const link = externalLink(value)
  if (!link) return undefined
  const parsed = new URL(link)
  return parsed.pathname === '/' && !parsed.search && !parsed.hash ? parsed.origin : undefined
}

export const langCode = (lang: Locale) => ({ en: 'en', zh: 'zh-Hans', pt: 'pt-BR' })[lang]

export const social = {
  GitHub: externalLink(import.meta.env.PUBLIC_GITHUB_URL) ?? repository,
  X: externalLink(import.meta.env.PUBLIC_X_URL),
  Discord: externalLink(import.meta.env.PUBLIC_DISCORD_URL),
}

export function labels(locale: Locale) {
  const t = translate(locale)
  return {
    skip: t('Skip to content', '跳到正文', 'Pular para o conteúdo'),
    menu: t('Menu', '菜单', 'Menu'),
    home: t('Home', '首页', 'Início'),
    tour: t('Desktop demo', '桌面演示', 'Demo do desktop'),
    layouts: t('Layouts', '窗口布局', 'Layouts'),
    backTop: t('Back to top', '返回顶部', 'Voltar ao topo'),
    guides: t('Guides', '指南', 'Guias'),
    docs: t('Docs', '文档', 'Docs'),
    legal: t('Legal', '法律信息', 'Jurídico'),
    players: t('For players', '玩家指南', 'Para jogar'),
    creators: t('For creators', '开发指南', 'Para criar'),
    marketplace: t('Marketplace', '插件市场', 'Mercado'),
    linux: t('Install on Linux', '在 Linux 上安装', 'Instalar no Linux'),
    try: t('Try the island', '体验小岛', 'Explorar a ilha'),
    platform: {
      mac: t('Try on Mac', '在 Mac 上试用', 'Testar no Mac'),
      windows: t('Try on Windows', '在 Windows 上试用', 'Testar no Windows'),
      web: t('Try on Web', '在网页中试用', 'Testar na web'),
    },
    trialSummary: t(
      'Explore a sample island for one session. Progress lasts until you leave. For real apps, the Wayland compositor and local MCP tools, use Linux.',
      '体验版使用独立的示例小岛，进度仅保留到本次体验结束。要运行真实应用、使用 Wayland 合成器和本地 MCP 工具，请安装 Linux 版。',
      'Explore uma ilha de exemplo durante uma sessão. O progresso dura até você sair. Para usar aplicativos reais, o compositor Wayland e ferramentas MCP locais, use o Linux.',
    ),
    offline: t(
      'Trial files aren’t available here yet. Choose a platform for build instructions.',
      '本站当前版本不含体验包。选择平台即可查看构建步骤。',
      'Esta versão do site não inclui demonstrações. Escolha uma plataforma para ver como compilar.',
    ),
    guide: t('Build guide', '构建指南', 'Como compilar'),
    setup: t('Setup guide', '运行指南', 'Como iniciar'),
    github: t('View on GitHub', '在 GitHub 上查看', 'Ver no GitHub'),
    private: t('Source links and workflow files require access to the private GitHub repository.', '访问源码链接和工作流文件需要私有 GitHub 仓库的访问权限。', 'Os links do código e os arquivos do fluxo de trabalho exigem acesso ao repositório privado no GitHub.'),
    copy: t('Copy', '复制', 'Copiar'),
    copied: t('Copied', '已复制', 'Copiado'),
    manual: t('Select and copy the text', '请选中文本并复制', 'Selecione e copie o texto'),
    previous: t('Previous', '上一张', 'Anterior'),
    next: t('Next', '下一张', 'Próxima'),
    close: t('Close', '关闭', 'Fechar'),
    about: t('About', '关于', 'Sobre'),
    language: t('Language', '语言', 'Idioma'),
    links: t('Community', '社区', 'Comunidade'),
    unavailable: t('Unavailable', '暂不可用', 'Indisponível'),
    privacy: t('Privacy', '隐私说明', 'Privacidade'),
    terms: t('Terms', '使用条款', 'Termos'),
    plugins: t('Plugin guide', '插件开发', 'Guia de plugins'),
    assets: t('3D assets', '3D 资源', 'Modelos 3D'),
    mcp: t('Connect MCP', '连接 MCP', 'Conectar o MCP'),
    agents: t('Agent handbook', '智能体手册', 'Manual do agente'),
    markdown: t('This page as Markdown', '本页 Markdown 版', 'Esta página em Markdown'),
    agentDocs: t('Docs for agents', '面向智能体的文档', 'Documentação para agentes'),
    toDark: t('Switch to dark appearance', '切换到深色外观', 'Mudar para o modo escuro'),
    toLight: t('Switch to light appearance', '切换到浅色外观', 'Mudar para o modo claro'),
    play: t('Play in your browser', '在浏览器中游玩', 'Jogue no navegador'),
  }
}
