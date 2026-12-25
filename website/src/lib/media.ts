export type Slide =
  | { type: 'image'; image: string; caption: string }
  | { type: 'video'; video: string; image: string; caption: string }
  | { type: 'description'; title: string; caption: string; colors?: string[] }

export const photo = (image: string, caption: string): Slide => ({ type: 'image', image, caption })
