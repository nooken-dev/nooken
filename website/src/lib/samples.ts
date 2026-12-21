import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

export const sampleIds = ['harbor-notes', 'harbor-colors', 'breakwater', 'harbor-paint'] as const
export type Sample = typeof sampleIds[number]
export function archive(id: Sample) {
  return readFileSync(resolve('../game/assets/art/samples/addons', id + '.zip'))
}
