import { translate, type Locale } from './site'

// One playhead for the camera, controls, scrolling and still-image version.
// The cast and placement animation follow this same timeline in moon/tour.gd.
export const stops = [0, .41, .755, 1] as const
export const highlights = [.327, .635, .971] as const
export const buildings = ['greenhouse', 'solar', 'flag', 'rover', 'dish', 'crate', 'beacon', 'habitat'] as const
export const posters = ['arrival', 'desk', 'build', 'agent'] as const
export const launcherTime = .151
export const duration = 20

export type TourMode = 'play' | 'navigate' | 'scroll'

// Distances are fractions of the 20 second scene. Keep the page responsive
// to a wheel flick, but never spend a delayed frame catching up in one jump.
export function advanceTour(time: number, target: number, deltaMs: number, mode: TourMode) {
  const dt = Math.min(deltaMs, 50) / 1000
  if (mode === 'play') return Math.min(target, time + dt / duration)
  const remaining = target - time
  if (Math.abs(remaining) < .0004) return target
  // Preserve the game's 1.12s arrival (ARRIVAL..LANDING in moon/tour.gd)
  // and the walk that follows, even on the longest chapter change.
  const arriving = time >= .737 && time <= .81
  const limit = mode === 'scroll' ? (arriving ? .14 : .48)
    : arriving ? 1 / duration : time > .81 && time < .9 ? .09 : .16
  const eased = Math.abs(remaining) * (1 - Math.exp(-dt / .075))
  return time + Math.sign(remaining) * Math.min(eased, limit * dt)
}

const between = (t: number, start: number, end: number, edge: number) =>
  Math.max(0, Math.min(1, (t - start) / edge, (end - t) / edge))

export function tourFrame(time: number) {
  const t = Math.max(0, Math.min(time, 1))
  const step = t < stops[1] ? 0 : t < stops[2] ? 1 : 2
  return {
    step,
    progress: (t - stops[step]) / (stops[step + 1] - stops[step]),
    poster: t < .11 ? 0 : t < .51 ? 1 : t < .78 ? 2 : 3,
    launcher: between(t, .122, .226, .018),
    query: 'chrome'.slice(0, Math.max(0, Math.floor((t - .154) * 156))),
    open: between(t, .211, .413, .035),
    builder: between(t, .493, .742, .036),
    ready: t >= .897,
  }
}

// Changing chapters should move the camera through the world without
// opening and closing unrelated applications on the way.
export function chapterFrame(time: number, from: number, to: number) {
  const view = tourFrame(time)
  const start = tourFrame(from)
  const end = tourFrame(to)
  for (const panel of ['launcher', 'open', 'builder'] as const) {
    if (!start[panel] && !end[panel]) view[panel] = 0
    else if (!end[panel]) view[panel] = Math.min(view[panel], Math.max(0, 1 - Math.abs(time - from) / .047))
  }
  if (end.launcher || start.launcher) view.query = ''
  return view
}

export function tourCopy(locale: Locale) {
  const t = translate(locale)
  return {
    caption: t('Moon · Guided demo', '月球 · 互动演示', 'Lua · Demonstração guiada'),
    loading: t('Loading 3D scene…', '正在加载三维场景…', 'Carregando cena 3D…'),
    description: t('A player opens a simulated browser on the Moon, builds while a coding agent runs tests and meets the fox carrying the results.',
      '玩家在月球上打开模拟浏览器，趁编程智能体运行测试时建造设施，再从狐狸那里查看测试结果。',
      'Na Lua, um astronauta abre um navegador simulado, constrói enquanto um agente roda testes e recebe o resultado de uma raposa.'),
    play: t('Play demo', '播放演示', 'Reproduzir'),
    pause: t('Pause', '暂停', 'Pausar'),
    replay: t('Replay', '重播', 'Repetir'),
    orbit: t('Drag to look around', '拖动环顾四周', 'Arraste para olhar ao redor'),
    view: t('Camera angle', '镜头角度', 'Ângulo da câmera'),
    reset: t('Reset camera', '重置视角', 'Redefinir câmera'),
    desk: t('Open the launcher', '打开启动器', 'Abrir o inicializador'),
    launch: t('Open the browser', '打开浏览器', 'Abrir o navegador'),
    build: t('Open Builder', '打开建造工具', 'Abrir o construtor'),
    place: t('Choose a building', '选择建筑', 'Escolha o que construir'),
    objects: [
      t('Orchard dome', '果园穹顶', 'Pomar'), t('Solar array', '太阳阵列', 'Painéis solares'),
      t('Expedition flag', '远征旗', 'Bandeira'), t('Lunar rover', '月球漫游者', 'Rover lunar'),
      t('Tracking dish', '跟踪天线', 'Antena'), t('Cargo crate', '货箱', 'Caixa de carga'),
      t('Landing beacon', '着陆信标', 'Sinalizador'), t('Lunar habitat', '月球生境', 'Habitat lunar'),
    ],
    done: t('Done', '完成', 'Concluir'),
    notification: t('Tide tests · Done', '潮汐测试 · 完成', 'Testes de marés · Concluído'),
    read: t('Open the fox’s results', '查看狐狸带来的测试结果', 'Ver os resultados da raposa'),
    close: t('Back to the Moon', '返回月球', 'Voltar à Lua'),
    browser: {
      terminal: t('Terminal', '终端', 'Terminal'),
      name: t('Tide forecast', '潮汐预报', 'Previsão de marés'),
      peak: t('High tide', '高潮', 'Maré alta'),
      agent: t('Coding agent', '编程智能体', 'Agente de código'),
      request: t('Check the next high tide calculation.', '检查下次高潮时间的计算结果。', 'Verifique o cálculo da próxima maré alta.'),
      working: t('Running tests…', '正在运行测试…', 'Executando testes…'),
      answer: t('All eight tests passed.', '八个测试全部通过。', 'Os oito testes passaram.'),
    },
    steps: [
      {
        label: t('Work', '工作', 'Trabalhar'),
        title: t('A desk on the Moon.', '月球上的办公桌。', 'Uma mesa na Lua.'),
        body: t('Every desk holds your Linux apps. Here, a coding agent is testing a tide forecast in your browser.',
          '每张桌子都是一个 Linux 工作区。现在，编程智能体正在浏览器里测试潮汐预报。',
          'Cada mesa guarda seus apps Linux. Aqui, um agente de código testa a previsão de marés no seu navegador.'),
      },
      {
        label: t('Build', '建造', 'Construir'),
        title: t('Build while you wait.', '等的时候，动手建造。', 'Construa enquanto espera.'),
        body: t('Your browser stays open and the tests keep running. What would you add to your Moon base?',
          '浏览器仍然开着，测试也在继续。你想给月球基地添点什么？',
          'O navegador fica aberto e os testes continuam. O que você acrescentaria à sua base lunar?'),
      },
      {
        label: t('Return', '返回', 'Voltar'),
        title: t('Your agent finds you.', '智能体会来找你。', 'Seu agente vem até você.'),
        body: t('When the tests finish, the fox brings you the results. One click takes you back to the same window.',
          '测试完成后，狐狸会把结果带给你。点一下就能回到刚才的窗口。',
          'Quando os testes terminam, a raposa traz os resultados. Um clique leva você de volta à mesma janela.'),
      },
    ],
  }
}
