// Settings and the site share one storyboard. Keep the GDScript out of the
// client bundle and fail the build if a layout ever stops exporting rectangles.
import source from '../../../game/ui/settings/window_preview.gd?raw'

export const modes = ['dwindle', 'tiled', 'floating', 'niri'] as const
export type Mode = typeof modes[number]
export type Pane = [x: number, y: number, width: number, height: number]
export type Storyboard = Record<Mode, Pane[][]>

export function layoutFrames(script: string): Storyboard {
  const match = /const SCENES := (\{[\s\S]*?\n\})/.exec(script)
  if (!match) throw new Error('No Settings layout previews found in window_preview.gd')
  const scenes = JSON.parse(match[1])
  const output = {} as Storyboard
  for (const mode of modes) {
    const steps = scenes[mode] as Pane[][] | undefined
    if (!steps?.length || !steps.every(step => step.length > 0 && step.length <= 4 &&
      step.every(pane => pane.length === 4 && pane.every(Number.isFinite) && pane[2] > 0 && pane[3] > 0))) {
      throw new Error('Invalid Settings layout preview for ' + mode)
    }
    output[mode] = steps
  }
  return output
}

export const frames = layoutFrames(source)
