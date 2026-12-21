import { translate, type Locale } from './site'

export type Slide =
  | { type: 'image'; image: string; caption: string }
  | { type: 'video'; video: string; image: string; caption: string }
  | { type: 'description'; title: string; caption: string; colors?: string[] }

export const photo = (image: string, caption: string): Slide => ({ type: 'image', image, caption })
export const clip = (video: string, image: string, caption: string): Slide => ({ type: 'video', video, image, caption })

export function tour(locale: Locale) {
  const t = translate(locale)
  return [
    {
      title: t('Apps at your island desk', '小岛书桌上的应用', 'Aplicativos na mesa da ilha'),
      media: photo('app-library', t('The Linux app picker with Calculator, Firefox and Files available on the island.', '小岛上的 Linux 应用选择器，可打开计算器、Firefox 和文件管理器。', 'O seletor de aplicativos Linux na ilha, com Calculadora, Firefox e Arquivos.')),
      text: t('The Linux player is a Wayland compositor. Open an installed app with Ctrl + Alt + A. Press V to wear the headset and arrange your windows in 3D.',
        'Linux 版本身就是 Wayland 合成器。按 Ctrl + Alt + A 打开已安装的应用，再按 V 戴上头显，在三维空间排列窗口。',
        'A versão Linux é um compositor Wayland. Abra um aplicativo instalado com Ctrl + Alt + A. Pressione V para usar o visor e organizar as janelas em 3D.'),
    },
    {
      title: t('Build a studio', '搭建工作室', 'Construa um estúdio'),
      media: clip('build', 'build', t('A player chooses a furnished room in Builder and walks inside.', '玩家在建造菜单选择带家具的房间，然后走进屋内。', 'Uma pessoa escolhe uma sala mobiliada no construtor e entra nela.')),
      text: t('Press B to build. Put your first desk by the water or start with a furnished room. Rotate with R and click a free patch of ground to place it.',
        '按 B 进入建造模式。在水边放张桌子，也可以直接选一间带家具的房间。按 R 旋转，在空地点击放置。',
        'Pressione B para construir. Ponha a primeira mesa à beira da água ou comece com uma sala mobiliada. Gire com R e clique em um espaço livre para posicionar.'),
    },
    {
      title: t('A desk per project', '给项目一张桌子', 'Uma mesa por projeto'),
      media: photo('work-corners', t('Work corners showing Seaside Studio and Field Notes with separate desks.', '工作区中的海边工作室与田野笔记各有自己的书桌。', 'Espaços Seaside Studio e Field Notes com mesas separadas.')),
      text: t('Press M to link a folder to a work corner. Each Linux computer can keep its own app sessions, even when two desks share a project.',
        '按 M 将文件夹关联到工作区。即使两张桌子共用一个项目，每台 Linux 电脑仍可保留自己的应用会话。',
        'Pressione M para vincular uma pasta a um espaço de trabalho. Cada computador Linux mantém suas próprias sessões, mesmo quando duas mesas compartilham o projeto.'),
    },
    {
      title: t('Give Pip a job', '交给 Pip 来办', 'Chame o Pip'),
      media: clip('pip', 'pip-reading', t('Pip’s activity panel and a video of the otter working on a task around the island.', '展示 Pip 的活动面板，以及水獭在小岛上执行任务的影片。', 'Painel de atividade do Pip e um vídeo da lontra trabalhando em uma tarefa na ilha.')),
      text: t('With Codex CLI set up, press Ctrl + J to send a task. Pip carries folders across the island and comes to find you when a decision is due.',
        '配置 Codex CLI 后，按 Ctrl + J 发送任务。Pip 会抱着文件夹穿过小岛，在需要决定时来找你。',
        'Com a CLI do Codex configurada, use Ctrl + J para enviar uma tarefa. Pip leva pastas pela ilha e vai até você quando precisa de uma decisão.'),
    },
    {
      title: t('Keep a photograph', '收藏一张照片', 'Guarde uma foto'),
      media: photo('display_case', t('A framed photograph and a portable radio on shelves in The Bindery.', '装订铺的陈列架上摆着相框和便携收音机。', 'Uma foto emoldurada e um rádio portátil nas prateleiras da Encadernadora.')),
      text: t('Paste an image into Pockets with Ctrl + V. Put the picture on a shelf and come back to it the next time you visit the room.',
        '按 Ctrl + V 把图片粘贴进口袋，摆到架子上。下次回到房间，它还在那里。',
        'Cole uma imagem nos bolsos com Ctrl + V. Coloque a foto na estante e encontre-a lá na próxima vez que entrar na sala.'),
    },
  ]
}
