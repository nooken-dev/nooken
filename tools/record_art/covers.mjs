import { lowTide, postcard, cove, paperBoats } from './shore.mjs'
import { sprout, tidepool, dew, fog } from './botanics.mjs'
import { dockLights, lanterns, stargaze } from './night.mjs'
import { indiaInk, blueprint } from './studio.mjs'

// Display order also determines the proof sheet sequence.
export const covers = {
  low_tide: lowTide,
  postcard,
  cove,
  paperboats: paperBoats,
  sprout,
  tidepool,
  docklights: dockLights,
  lanterns,
  ink: indiaInk,
  blueprint,
  dew,
  fog,
  stargaze,
}
