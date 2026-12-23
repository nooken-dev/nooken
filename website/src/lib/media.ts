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
      title: t('Keep a photograph', '收藏一张照片', 'Guarde uma foto'),
      media: photo('display_case', t('A framed photograph and a portable radio on shelves in The Bindery.', '装订铺的陈列架上摆着相框和便携收音机。', 'Uma foto emoldurada e um rádio portátil nas prateleiras da Encadernadora.')),
      text: t('Paste an image into Pockets with Ctrl + V. Put the picture on a shelf and come back to it the next time you visit the room.',
        '按 Ctrl + V 把图片粘贴进口袋，摆到架子上。下次回到房间，它还在那里。',
        'Cole uma imagem nos bolsos com Ctrl + V. Coloque a foto na estante e encontre-a lá na próxima vez que entrar na sala.'),
    },
  ]
}
