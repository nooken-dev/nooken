// Some Blender libraries contain multiple separate props. Their catalog IDs
// stay stable even as new siblings are added to the same source file.
export const objects = []

function shelf(group, directory, entries) {
  for (const [kind, label, styles, motion, angle, source = kind + '.glb'] of entries) {
    const path = directory + '/' + source
    const id = source === kind + '.glb' || source.includes('#') ? path : path + '#' + kind
    objects.push({ id, kind, label, styles, motion, angle, path, group })
  }
}

shelf('Attention', 'game/world/people', [
  ['balloons', 'Balloons', 1, 'Sway tethers', [29, 21], 'attention_props.glb'],
  ['bottle', 'Bottle', 1, 'Lift stopper', [29, 21], 'attention_props.glb'],
  ['cinder', 'Cinder', 1, '', [29, 21], 'attention_props.glb'],
  ['fairy', 'Fairy', 1, 'Flutter and wave', [29, 21], 'attention_props.glb'],
  ['glass_tap', 'Glass tap', 1, '', [15, 12], 'attention_props.glb'],
  ['harness', 'Harness', 1, '', [29, 21], 'attention_props.glb'],
  ['lantern', 'Lantern', 1, 'Signal SOS', [29, 21], 'attention_props.glb'],
  ['sweat_drop', 'Sweat Drop', 1, '', [29, 21], 'attention_props.glb'],
  ['umbrella', 'Umbrella', 1, '', [29, 21], 'attention_props.glb'],
])

shelf('Building', 'game/features/objects/meshes', [
  ['arch', 'Arch', 6, '', [29, 21]],
  ['door', 'Door', 6, 'Slide doors', [29, 21]],
  ['gate', 'Gate', 6, 'Slide gate', [29, 21]],
  ['roof', 'Roof', 6, '', [27, 52]],
  ['roof_centre', 'Roof Centre', 6, '', [27, 52]],
  ['roof_corner', 'Roof Corner', 6, '', [27, 52]],
  ['roof_eave', 'Roof Eave', 6, '', [27, 52]],
  ['roof_end', 'Roof End', 6, '', [27, 52]],
  ['roof_ridge', 'Roof Ridge', 6, '', [27, 52]],
  ['wall', 'Wall', 6, '', [29, 21]],
  ['window', 'Window', 6, '', [29, 21]],
])

shelf('Building', 'game/world/scenery', [
  ['fence', 'Fence', 1, '', [29, 21]],
  ['house', 'House', 6, 'Open door', [29, 21]],
  ['shop', 'Shop', 6, 'Open door', [29, 21]],
])

shelf('Building', 'game/world/props', [
  ['foundation', 'Foundation', 6, '', [27, 52]],
  ['parcel', 'Parcel', 1, '', [27, 52]],
])

shelf('Christmas', 'plugins/christmas/godot/meshes', [
  ['bauble_stand', 'Bauble Stand', 6, 'Swing baubles', [29, 21]],
  ['candy_canes', 'Candy Canes', 6, '', [29, 21]],
  ['christmas_tree', 'Christmas Tree', 6, 'Twinkle', [29, 21]],
  ['cookie_plate', 'Cookie Plate', 6, '', [27, 52]],
  ['gingerbread', 'Gingerbread', 6, 'Cookie dance', [29, 21]],
  ['gingerbread_house', 'Gingerbread House', 6, 'Open door', [29, 21]],
  ['holiday_cocoa', 'Holiday Cocoa', 6, 'Rising steam', [29, 21]],
  ['holiday_gifts', 'Holiday Gifts', 6, '', [29, 21]],
  ['holly_chair', 'Holly Chair', 6, '', [29, 21]],
  ['holly_wreath', 'Holly Wreath', 6, '', [29, 21]],
  ['light_garland', 'Light Garland', 6, 'Swing lights', [29, 21]],
  ['midnight_clock', 'Midnight Clock', 6, 'Clock and pendulum', [29, 21]],
  ['new_year_stars', 'New Year Stars', 6, 'Fireworks', [12, 8]],
  ['reindeer', 'Reindeer', 6, 'Nod', [29, 21]],
  ['sleigh_sofa', 'Sleigh Sofa', 6, '', [29, 21]],
  ['snow_globe', 'Snow Globe', 6, 'Falling snow', [29, 21]],
  ['snow_globe_glass', 'Snow Globe Glass', 1, '', [29, 21]],
  ['snowflake_rug', 'Snowflake Rug', 6, '', [27, 52]],
  ['snowman', 'Snowman', 6, 'Sway', [29, 21]],
  ['stocking_hearth', 'Stocking Hearth', 6, 'Firelight', [29, 21]],
  ['tabletop_fir', 'Tabletop Fir', 6, 'Twinkle', [29, 21]],
  ['toy_train', 'Toy Train', 6, 'Run train', [27, 52]],
  ['winter_chalet', 'Winter Chalet', 6, 'Open door', [29, 21]],
  ['winter_lantern', 'Winter Lantern', 6, '', [29, 21]],
  ['yule_table', 'Yule Table', 6, '', [29, 21]],
])

shelf('Coast', 'game/world/scenery/coast', [
  ['meadow', 'Meadow', 1, 'Tide', [27, 52]],
  ['tide', 'Ocean', 1, 'Waves', [0, 70]],
  ['spring', 'Waterfall', 1, 'Cascade', [29, 21]],
])

shelf('Conference', 'game/features/objects/furniture', [
  ['conference_table', 'Conference Table', 6, '', [29, 21]],
  ['handout', 'Handout', 6, '', [27, 52]],
  ['meeting_banner', 'Meeting Banner', 6, '', [15, 12]],
  ['meeting_tv', 'Meeting TV', 6, '', [15, 12]],
  ['slide_deck', 'Slide Deck', 6, '', [29, 21]],
  ['whiteboard', 'Whiteboard', 6, '', [15, 12]],
])

shelf('Devices', 'game/features/objects/meshes', [
  ['computer', 'Computer', 6, 'Lighthouse', [29, 21]],
  ['lamp_desk', 'Desk lamp', 6, '', [29, 21]],
  ['fan', 'Fan', 6, 'Spin fan', [29, 21]],
  ['hub', 'Hub', 6, '', [29, 21]],
  ['keyboard', 'Keyboard', 6, '', [27, 52]],
  ['radio', 'Radio', 6, '', [29, 21]],
  ['tv', 'Television', 6, 'Lighthouse', [15, 12]],
  ['tuner', 'Tuner', 6, '', [29, 21]],
])

shelf('Devices', 'game/ui/debug_console', [
  ['debug_console', 'Debug Console', 6, '', [29, 21], 'console.glb'],
])

shelf('Devices', 'game/features/keypad', [
  ['keypad', 'Keypad', 6, 'Press switches', [27, 52]],
])

shelf('Devices', 'game/features/cinema', [
  ['wall_cinema', 'Wall cinema', 6, '', [15, 12], 'frame.glb'],
])

shelf('Effects', 'game/world/scenery/effects', [
  ['smoke', 'Chimney smoke', 1, 'Rising smoke', [29, 21], 'mist.glb'],
])

shelf('Effects', 'game/world', [
  ['leaf', 'Wind leaf', 2, '', [27, 52], 'gust.glb'],
  ['throat', 'Wormhole', 1, 'Spiral', [0, 0], 'gust.glb'],
])

shelf('Field kit', 'game/world/people', [
  ['folder', 'Folder', 1, 'Read document', [29, 21], 'field_kit.glb'],
  ['lens', 'Lens', 1, '', [29, 21], 'field_kit.glb'],
  ['control', 'Request buttons', 1, 'Press buttons', [15, 12], 'field_kit.glb'],
  ['review', 'Review button', 1, 'Press button', [15, 12], 'field_kit.glb'],
  ['terminal', 'Terminal', 1, 'Tilt display', [-151, 28], 'field_kit.glb'],
])

shelf('Garden', 'game/features/garden', [
  ['cherry_tree', 'Cherry Tree', 6, 'Falling petals', [29, 21]],
  ['garden_bench', 'Garden Bench', 6, '', [29, 21]],
  ['hedge', 'Hedge', 6, 'Breeze', [29, 21]],
  ['koi_pond', 'Koi Pond', 6, 'Fish and ripples', [27, 52]],
  ['parasol', 'Parasol', 6, '', [29, 21]],
  ['picnic', 'Picnic', 6, '', [27, 52]],
  ['rose_arch', 'Rose Arch', 6, 'Breeze', [29, 21]],
  ['stepping_stones', 'Stepping Stones', 6, '', [27, 52]],
  ['stone_lantern', 'Stone Lantern', 6, 'Flicker', [29, 21]],
  ['sunflowers', 'Sunflowers', 6, 'Breeze', [29, 21]],
  ['tulips', 'Tulips', 6, 'Breeze', [29, 21]],
  ['windmill', 'Windmill', 6, 'Turn sails', [29, 21]],
])

shelf('Interiors', 'game/features/interiors', [
  ['book_divider', 'Book Divider', 6, 'Slide drawer', [29, 21]],
  ['calendar', 'Calendar', 6, '', [15, 12]],
  ['desk_chair', 'Desk Chair', 6, 'Swivel seat', [29, 21]],
  ['floor_plant', 'Floor Plant', 6, 'Breeze', [29, 21]],
  ['hanging_vines', 'Hanging Vines', 6, 'Breeze', [15, 12]],
  ['tea_table', 'Tea Table', 6, 'Slide drawer', [29, 21]],
  ['wall_clock', 'Wall Clock', 6, 'Clock hands', [15, 12]],
  ['wall_light', 'Wall Light', 6, 'Switch light', [29, 21]],
  ['wall_shelf', 'Wall Shelf', 6, '', [29, 21]],
  ['workbench', 'Workbench', 6, 'Slide drawer', [29, 21]],
])

shelf('Moon', 'plugins/moon/godot', [
  ['basalt', 'Basalt', 1, '', [29, 21], 'lunar.glb'],
  ['moon_beacon', 'Beacon', 6, '', [29, 21], 'lunar.glb'],
  ['cabin_base', 'Cabin Base', 6, '', [27, 52], 'lunar.glb'],
  ['cabin_locker', 'Cabin Locker', 6, '', [29, 21], 'lunar.glb'],
  ['cabin_window', 'Cabin Window', 6, '', [29, 21], 'lunar.glb'],
  ['conduit', 'Conduit', 1, 'Relay beam', [29, 21], 'horizon.glb'],
  ['moon_crate', 'Crate', 6, '', [29, 21], 'lunar.glb'],
  ['dust_clump', 'Dust Clump', 1, '', [29, 21], 'lunar.glb'],
  ['ember', 'Ember', 1, '', [29, 21], 'lunar.glb'],
  ['exhaust', 'Exhaust', 1, '', [29, 21], 'lunar.glb'],
  ['firmament', 'Firmament', 1, '', [162, 7], 'horizon.glb'],
  ['moon_flag', 'Flag', 6, '', [29, 21], 'lunar.glb'],
  ['moon_greenhouse', 'Greenhouse', 6, '', [29, 21], 'lunar.glb'],
  ['moon_habitat', 'Habitat', 6, 'Open airlock', [29, 21], 'lunar.glb'],
  ['helmet', 'Helmet', 1, '', [29, 21], 'lunar.glb'],
  ['regolith', 'Moon surface', 1, '', [29, 21], 'horizon.glb'],
  ['moon_dish', 'Relay dish', 6, 'Sweep receiver', [29, 21], 'lunar.glb'],
  ['relay_pad', 'Relay Pad', 1, '', [27, 52], 'lunar.glb'],
  ['rocket', 'Rocket', 6, 'Open hatch', [29, 21], 'lunar.glb'],
  ['moon_rover', 'Rover', 6, 'Roll wheels', [29, 21], 'lunar.glb'],
  ['tread', 'Rover track', 1, '', [27, 52], 'horizon.glb'],
  ['moon_solar', 'Solar panel', 6, '', [29, 21], 'lunar.glb'],
  ['visor_fit', 'Visor clearance', 1, '', [29, 21], 'horizon.glb'],
])

shelf('Objects', 'game/features/objects/meshes', [
  ['archive', 'Archive', 6, '', [29, 21]],
  ['basket', 'Basket', 6, '', [27, 52]],
  ['bed', 'Bed', 6, '', [29, 21]],
  ['case', 'Case', 6, 'Lift lid', [29, 21]],
  ['chair', 'Chair', 6, '', [29, 21]],
  ['code', 'Code', 6, '', [15, 12]],
  ['code_pin', 'Code Pin', 6, '', [15, 12]],
  ['desk', 'Desk', 6, '', [29, 21]],
  ['display_rack', 'Display Rack', 6, '', [29, 21]],
  ['frame', 'Frame', 6, '', [15, 12]],
  ['link', 'Link compass', 6, '', [15, 12]],
  ['disc', 'Optical disc', 6, 'Spin disc', [27, 52]],
  ['paper', 'Paper', 6, '', [15, 12]],
  ['photo', 'Photo', 6, '', [15, 12]],
  ['plant', 'Plant', 6, '', [29, 21]],
  ['rug', 'Rug', 6, '', [27, 52]],
  ['shelf', 'Shelf', 6, '', [29, 21]],
  ['sofa', 'Sofa', 6, '', [29, 21]],
  ['table', 'Table', 6, '', [29, 21]],
  ['tape', 'Tape', 6, '', [15, 12]],
  ['usb', 'USB drive', 6, '', [27, 52]],
  ['wall_frame', 'Wall Frame', 6, '', [15, 12]],
])

shelf('Office', 'game/plugins/host/location/waterfront/meshes', [
  ['office_cabinet', 'Cabinet', 6, '', [29, 21], 'furnishings.glb'],
  ['office_chair', 'Chair', 6, '', [29, 21], 'furnishings.glb'],
  ['office_coffee', 'Coffee station', 6, '', [29, 21], 'furnishings.glb'],
  ['office_conference', 'Conference table', 6, '', [29, 21], 'furnishings.glb'],
  ['office_copier', 'Copier', 6, '', [29, 21], 'furnishings.glb'],
  ['office_desk', 'Desk', 6, '', [29, 21], 'furnishings.glb'],
  ['office_supplies', 'Desk supplies', 6, '', [29, 21], 'furnishings.glb'],
  ['office_divider', 'Divider', 6, '', [29, 21], 'furnishings.glb'],
  ['office_elevator', 'Elevator', 6, 'Change floors', [29, 21], 'furnishings.glb'],
  ['office_kitchen', 'Kitchen', 6, '', [29, 21], 'furnishings.glb'],
  ['office_plant', 'Plant', 6, '', [29, 21], 'furnishings.glb'],
  ['office_reception', 'Reception', 6, '', [29, 21], 'furnishings.glb'],
  ['office_sink', 'Sink', 6, '', [29, 21], 'furnishings.glb'],
  ['office_toilet', 'Toilet', 6, '', [29, 21], 'furnishings.glb'],
  ['office_cooler', 'Water cooler', 6, '', [29, 21], 'furnishings.glb'],
  ['waterfront', 'Waterfront', 1, 'Harbour lights', [27, 52]],
  ['office_whiteboard', 'Whiteboard', 6, '', [29, 21], 'furnishings.glb'],
])

shelf('Office walls', 'game/plugins/host/location/waterfront/meshes', [
  ['arch2', 'Arch · 2 m', 6, '', [15, 12], 'building.glb'],
  ['curtain4', 'Curtains · 4 m', 1, 'Draw curtains', [15, 12], 'curtains.glb'],
  ['curtain6', 'Curtains · 6 m', 1, 'Draw curtains', [15, 12], 'curtains.glb'],
  ['curtain12', 'Curtains · 12 m', 1, 'Draw curtains', [15, 12], 'curtains.glb'],
  ['sign', 'Door plaque', 6, '', [15, 12], 'building.glb'],
  ['deck', 'Office floor', 2, '', [27, 52], 'building.glb'],
  ['office_teleport', 'Teleport doorway', 6, 'Open doorway', [15, 12], 'building.glb'],
  ['wall2', 'Wall · 2 m', 6, '', [15, 12], 'building.glb'],
  ['wall10', 'Wall · 10 m', 6, '', [15, 12], 'building.glb'],
  ['wall15', 'Wall · 15 m', 6, '', [15, 12], 'building.glb'],
  ['window4', 'Window · 4 m', 6, 'Draw curtains', [15, 12], 'building.glb'],
  ['window6', 'Window · 6 m', 6, 'Draw curtains', [15, 12], 'building.glb'],
  ['window12', 'Window · 12 m', 6, 'Draw curtains', [15, 12], 'building.glb'],
])

shelf('Patterns', 'game/features/patterns', [
  ['crest_rug', 'Crest Rug', 6, '', [27, 52]],
  ['crest_rug', 'Crest Rug · print', 10, '', [27, 52], 'panels.glb'],
  ['garden_flag', 'Garden Flag', 6, 'Wind', [15, 12]],
  ['garden_flag', 'Garden Flag · print', 10, 'Wind', [15, 12], 'panels.glb'],
  ['studio_sign', 'Studio Sign', 6, '', [15, 12]],
  ['studio_sign', 'Studio Sign · print', 10, '', [15, 12], 'panels.glb'],
])

shelf('Regions', 'game/world/regions', [
  ['alpine', 'Alpine', 1, 'Breeze', [29, 21]],
  ['alpine_cay', 'Alpine Cay', 1, 'Breeze', [29, 21]],
  ['alpine_foam', 'Alpine Foam', 1, 'Waves', [27, 52]],
  ['peaks', 'Alpine peaks', 1, '', [29, 21]],
  ['autumn', 'Autumn', 1, 'Breeze', [29, 21]],
  ['autumn_cay', 'Autumn Cay', 1, 'Breeze', [29, 21]],
  ['autumn_foam', 'Autumn Foam', 1, 'Waves', [27, 52]],
  ['coral', 'Coral', 1, 'Breeze', [29, 21]],
  ['coral_cay', 'Coral Cay', 1, 'Breeze', [29, 21]],
  ['coral_foam', 'Coral Foam', 1, 'Waves', [27, 52]],
  ['gondola', 'Gondola', 1, '', [29, 21]],
  ['mist_cay', 'Mist Cay', 1, 'Breeze', [29, 21]],
  ['mist_foam', 'Mist Foam', 1, 'Waves', [27, 52]],
  ['mist', 'Misty Inlet', 1, 'Breeze', [29, 21]],
])

shelf('Samples', 'game/assets/art/samples/addons', [
  ['harbor-notes', 'Harbor Notes · marker', 1, '', [29, 21], 'harbor-notes.zip#marker.glb'],
])

shelf('Scenery', 'game/world/scenery', [
  ['bush', 'Bush', 6, 'Breeze', [29, 21]],
  ['cloud', 'Cloud', 1, 'Drift', [29, 21]],
  ['dinghy', 'Dinghy', 1, '', [27, 52]],
  ['pier', 'Ferry pier', 1, '', [29, 21]],
  ['fir', 'Fir', 6, 'Breeze', [29, 21]],
  ['flowers', 'Flowers', 6, 'Breeze', [27, 52]],
  ['headland', 'Headland', 6, 'Breeze', [29, 21]],
  ['islet', 'Islet', 6, 'Breeze', [29, 21]],
  ['mailbox', 'Mailbox', 6, '', [29, 21]],
  ['pear_tree', 'Pear Tree', 6, 'Breeze', [29, 21]],
  ['pear_tree_near', 'Pear tree · near', 6, 'Breeze', [29, 21]],
  ['ridge', 'Ridge', 6, '', [29, 21]],
  ['rock', 'Rock', 6, 'Breeze', [29, 21]],
  ['shingle', 'Shingle', 1, '', [27, 52]],
  ['shoal', 'Shoal', 6, '', [27, 52]],
  ['sloop', 'Sloop', 1, '', [27, 52]],
  ['starfish', 'Starfish', 1, '', [27, 52]],
  ['lamp', 'Street lamp', 1, '', [29, 21]],
  ['verge', 'Verge', 6, 'Breeze', [29, 21]],
  ['waterline', 'Waterline', 1, 'Waves', [27, 52]],
])

shelf('Streams', 'game/world/streams', [
  ['buttercups', 'Buttercups', 1, 'Breeze', [27, 52]],
  ['clover', 'Clover', 1, 'Breeze', [27, 52]],
  ['daisies', 'Daisies', 1, 'Breeze', [27, 52]],
  ['deck', 'Deck', 1, '', [27, 52]],
  ['lavender', 'Lavender', 1, 'Breeze', [27, 52]],
  ['lotus', 'Lotus', 1, '', [27, 52]],
  ['moss', 'Moss', 1, 'Breeze', [27, 52]],
  ['pebbles', 'Pebbles', 1, '', [27, 52]],
  ['poppies', 'Poppies', 1, 'Breeze', [27, 52]],
  ['rushes', 'Rushes', 1, 'Breeze', [27, 52]],
  ['steps', 'Steps', 1, '', [27, 52]],
])

shelf('Visitors', 'plugins/harbor-robot', [
  ['harbor-robot', 'Harbor Robot', 1, 'Idle', [15, 12]],
])

shelf('Visitors', 'tests/game/fixtures/messenger_art', [
  ['messenger', 'Hermes', 1, '', [15, 12]],
])

shelf('Visitors', 'game/world/people', [
  ['kitt_portal', 'Kitt · courier', 1, 'GoThere', [15, 12]],
])

shelf('Wardrobe', 'game/world/people', [
  ['beret', 'Beret', 8, '', [15, 12], 'agent_wardrobe.glb'],
  ['headset', 'Headset', 8, '', [15, 12], 'agent_wardrobe.glb'],
  ['scarf', 'Scarf', 8, '', [15, 12], 'agent_wardrobe.glb'],
  ['spectacles', 'Spectacles', 8, '', [15, 12], 'agent_wardrobe.glb'],
])

shelf('Wardrobe', 'game/plugins/bundled/watch', [
  ['wristwatch', 'Nooked Watch', 4, '', [-66, 17]],
])

shelf('Wardrobe', 'plugins/tailscale/godot', [
  ['pendant', 'Tailscale pendant', 2, '', [15, 12]],
])

shelf('Wardrobe', 'game/plugins/bundled/visor', [
  ['visor', 'VR headset', 1, '', [15, 12]],
])

shelf('Wildlife', 'game/world/ecology', [
  ['ant', 'Ant', 3, 'Walk', [44, 31]],
  ['cricket', 'Cricket', 3, 'Antennae', [44, 31]],
  ['fritillary', 'Fritillary', 6, 'Flutter', [44, 31]],
  ['hoverfly', 'Hoverfly', 3, 'Beat wings', [44, 31]],
  ['ladybird', 'Ladybird', 3, 'Walk', [44, 31]],
  ['sanderling', 'Sanderling', 4, 'Peck and look', [44, 31]],
])

shelf('Wildlife', 'game/world/scenery', [
  ['butterfly', 'Butterfly', 1, 'Flutter', [27, 52]],
  ['gull', 'Gull', 1, 'Flap wings', [34, 28]],
])

shelf('Workshop', 'game/features/board', [
  ['board', 'Board', 6, '', [15, 12]],
  ['pushpin', 'Pushpin', 1, '', [67, 24]],
])

shelf('Workshop', 'game/features/objects/assets', [
  ['enamel', 'Enamel compass', 6, '', [15, 12]],
  ['printer', 'Printer', 1, 'Move print head', [29, 21]],
])

shelf('Workshop', 'game/features/archive', [
  ['cabinet', 'Index cabinet', 6, 'File cards', [29, 21]],
])

shelf('Workshop', 'game/features/workshop/meshes', [
  ['mail', 'Mail', 6, '', [29, 21]],
  ['model', 'Model display', 6, '', [29, 21]],
  ['nas', 'Network storage', 6, 'Disk activity', [29, 21]],
  ['pdf', 'PDF document', 6, '', [29, 21]],
  ['plotter', 'Plotter', 6, 'Feed print', [29, 21]],
  ['sheet', 'Sheet', 6, '', [29, 21]],
  ['sorter', 'Sorter', 6, 'Sort mail', [29, 21]],
  ['toolbox', 'Toolbox', 6, '', [29, 21]],
])

shelf('Workshop', 'plugins/snapmaker/godot', [
  ['print_bed', 'Snapmaker print bed', 1, '', [27, 52]],
])

objects.sort((a, b) => a.group.localeCompare(b.group, 'en') || a.label.localeCompare(b.label, 'en', { numeric: true }))
