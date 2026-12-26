// Examples use the active interface. The Variables index shows bundled defaults.
const manual=(()=>{

const {metrics,buttons,scaleBounds}=gameData.paint
const size=key=>paintMetric(key)
const stock=path=>stockByPath.get(path)?.initial
const modes=['light','dark']
const family=type=>Object.entries(metrics).filter(([,m])=>m[0].startsWith(type+'_'))
const role=(key,mode)=>activeInterface()?.colors[mode]?.[key]??activeInterface()?.colors.shared?.[key]??
  stock(`ui.palette.${mode}.${key}`)??stock('ui.palette.shared.'+key)
function resolve(raw,mode){
  const seen=new Set()
  while(typeof raw==='string'&&raw.startsWith('$')&&!seen.has(raw)){
    seen.add(raw)
    const key=raw.slice(1)
    const accent=gameData.settingChoices.accent.ids[values.accent]
    raw=stock(`ui.colors.${mode}.${key}`)??stock(`ui.colors.${accent}.${key}`)??stock('ui.colors.'+key)
  }
  return raw
}
const dot=value=>/^#[\da-f]{6}([\da-f]{2})?$/i.test(value)?chipColor(value):''
const paintValue=value=>`<span class="paint-value">${dot(value)}${esc(value??'—')}</span>`
const jump=(label,id,symbol)=>act(label,'guideJump:sink-'+id,symbol)
commands.guideJump=jumpTo
const text=(label,copy,extra='')=>block(title(label)+hint(copy)+extra)
const table=(label,cols,lines)=>`<div class="data-scroll"><table class="bay-grid" aria-label="${esc(label)}">
  <thead><tr>${cols.map(c=>`<th scope="col">${c}</th>`).join('')}</tr></thead>
  <tbody>${lines.map(cells=>`<tr>${cells.map(c=>`<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`

// The compact picker highlights common roles. Variables includes every scoped role.
const roles=['card_outline','paper','white','divider','frame_rim','frame_edge','frame_shadow','ink','soft','heading',
  'button_face','control_outline','button_lip','active','active_ink','active_outline','active_lip','cancel_fill','danger_fill',
  'button_hover_accent','button_focus','button_disabled_background','button_disabled_text','input_border','input_face',
  'readonly_face','text_selection','toast_background','scroll_thumb','pine','teal','dark','sea','gold','tangerine','fog','mint','sun','coral']
function inspector(){
  const field=pick('guideRole','Role inspector',roles)
  const key=roles[values.guideRole||0]
  const uses=['surface','text','border'].filter(use=>modes.some(mode=>role(key+'_'+use,mode)!==undefined))
  const lines=['default',...uses].map(use=>[use[0].toUpperCase()+use.slice(1),...modes.map(mode=>{
    const raw=role(key+'_'+use,mode)??role(key,mode)
    const value=resolve(raw,mode)
    return paintValue(value)+(raw!==value?`<small>${esc(raw)}</small>`:'')
  })])
  return card('',field,table('Color role by appearance',['Use','Light','Dark'],lines),
    hint('The default applies unless a specific use overrides it. Look up $ names in Variables.'))
}
function materials(){
  const palette=[['paper','Paper'],['face','Raised surface'],['card-outline','Card edge'],['divider','Divider'],
    ['ink','Ink'],['soft','Secondary text'],['sea','Headings & On'],['active','Selection'],['active-outline','Selected outline'],
    ['active-ink','Selected ink'],['button-face','Button face'],['button-lip','Button bevel'],['ring','Focus'],['red','Error text'],
    ['cancel-fill','Cancel fill'],['danger-fill','Danger fill'],['control-outline','Control outline'],['quiet-outline','Managed outline'],
    ['hover-fill','Hover'],['hud-shortcut-hover','HUD hover'],['hud-shortcut-pressed','HUD press'],['fold-press','Accordion press'],
    ['table-header','Table header'],['tag-ready','Ready tag'],['shade','Drop shadow']]
  return actions(to('guide-composition','Screen patterns','tiled','primary'),to('kitchen','Kitchen sink','build'),find('Variables'),to('guide-plugins','Try a theme','paint'))+
    text('Card edges','Use card_outline around raised panels and tiles. Keep at least 3:1 contrast against both the paper and the fill. Save the softer divider for lines inside a card.',
      `<div class="guide-tiles" aria-label="Printer temperatures">${temperatureTiles()}</div>`)+
    inspector()+
    text('Paint roles','Try an accent in Appearance to see how it colors the menu paper, raised surfaces, headings and focus rings in Light and Dark. Use paper behind a dialog and white for raised surfaces.',
      `<div class="guide-colors">${palette.map(([key,label])=>`<div>${dot(token(key))}<div>${label}<small>${esc(token(key))}</small></div></div>`).join('')}</div>`)+
    text('Interactive controls','Pair button_face with control_outline and button_lip. HUD buttons darken in Light and lighten in Dark on hover, with a stronger shade change on press. A selection uses the chosen accent, active_ink and a check mark. Keep the keyboard focus outline visible.',
      actions(to('appearance','Accent color','paint'),to('devices','Try Devices','desktop'),to('config','Stock settings','list')))
}

// Both pages share a grid cell. The taller one reserves the height and the
// inactive one is inert, so the example keeps both focus and its footprint.
function composition(){
  const gaps=['XXS','SM','MD','LG']
  const styles=gaps.map(key=>'--pattern-'+key.toLowerCase()+':'+size(key)+'px').join(';')
  const link=settingsLink('hud_shortcuts','Add or remove shortcuts on the island.','Edit HUD','grid')
    .replace('data-go="hud_shortcuts"','data-act="patternPage:detail"')
  const example=`<div class="pattern-example" style="${styles}">
    <div class="pattern-tools">${title('One task per screen')}${button('Show spacing','data-act="patternMeasure" aria-pressed="false"','grid')}</div>
    ${hint('Try Edit HUD, remove the sample shortcut, then go Back. The sample has its own settings.')}
    <div class="pattern-pages">
      <section data-pattern-list>${title('Island HUD')}${link}
        ${sub('Travel shortcut','Only this example changes.', '<strong data-pattern-status role="status">Shown</strong>')}</section>
      <section data-pattern-detail inert>
        <div class="pattern-tools">${act('Back','patternPage:back','left')}${title('Edit HUD')}</div>
        ${sub('Travel','Opens your list of places.',act('Remove shortcut','patternRemove','trash','danger'))}
      </section>
      <section data-pattern-decision class="settings-change" inert>
        ${settingsDecisionCard('pattern-change','Remove Travel?','This removes the shortcut from the example. Your places stay saved.',
          'patternPage:cancel','patternSet:off','Remove shortcut','trash')}
      </section>
    </div>
    <div class="pattern-scale">${gaps.map((k,i)=>`<div><i style="width:${size(k)}px"></i><b>${k} · ${size(k)} px</b>
      <small>${['Label to hint','Icon to text','Row gutter','Section gap'][i]}</small></div>`).join('')}</div>
  </div>`
  return example+
    text('Choose the shortest path','Keep one setting and its feedback in the row. Group related rows under a short heading. Open a page for a separate task, a searchable list or a live preview. Inside Settings, MenuLayout.confirmation replaces the body while the player decides. Hide other actions and restore the original control on Cancel.',
      actions(to('audio','Inline controls','volume'),to('plugins','List and details','group'),to('window_settings','Live preview','window')))+
    text('Assign one home','Put preferences in Settings, items in Pockets and island actions in the HUD or the tool that performs them. Keep the same names, order and icons in the sidebar, compact picker and search. A second entry point opens the same destination. Back restores the previous selection, filter and scroll position in a list. When search opens a settings editor, Back shows the category that owns it and focuses the link. Close ends the task.')+
    text('Build from the outside in','MenuBook holds the title, navigation and optional footer still. Give the body one scroll direction. MenuLayout.section groups related rows, hint explains a field and link opens a destination. The parent sets the gap once. Wrap descriptions and actions before reducing type.')+
    text('Make actions predictable','Use one primary action for the next step. Use secondary for other actions, cancel for a safe exit and danger for destructive actions. Name the effect and focus Cancel first. A chevron opens a page. A launch arrow leaves the current surface. Pair an icon-only action with a name and a tooltip. Keep hints clear of nearby controls and the path between them.',
      actions(to('guide-buttons','Button recipes','pointer'),to('guide-fields','Fields and choices','sliders')))+
    text('Keep color choices legible','Use Paint.finish_swatch for item colors. Pair the check with its own contrasting surface. Give each swatch an accessible name, update the object preview and keep focus on the chosen finish.',actions(to('customize','Try a finish','paint')))+
    text('Build a tile once','Use Paint.shortcut_tile for Pockets, app and catalog tiles. Set the accessible name, then add the artwork and caption. Let the badge fit beside the icon and keep the same space for a selected or unselected tile.',actions(to('bag','Pockets','bag'),to('build','Build catalog','build')))+
    text('Offer a way forward','Say why a list is empty. Offer a related task for an empty folder, Clear filters when nothing matches, and Retry after a failed read. Keep the search and selection when retrying. In the sample below, the folder comes back on the next read.',
      actions(act('Empty project','drawerExample:empty','folder'),act('Unavailable project','drawerExample:unavailable','reload')))+
    text('Keep the target still','Hover changes the face in 120 ms. Press responds in 70 ms. A new page fades in over at most 160 ms. Only an editor that needs the width moves the far edge over 240 ms. These are stock timings. Respect Reduce motion and the interface speed setting.')+
    text('Review the journey','Use a pointer, then repeat with Tab, arrows, Enter and Esc. Check both appearances, a short window, enlarged controls and translated labels. Look for a visible focus ring, one clear next action and a way back at every step.',
      actions(to('guide-navigation','Navigation','list'),to('guide-type','Type and spacing','edit')))
}
commands.patternMeasure=()=>{
  const button=$('[data-act=patternMeasure]')
  const on=button.closest('.pattern-example').classList.toggle('measured')
  button.setAttribute('aria-pressed',String(on))
  button.innerHTML=icon('grid')+(on?'Hide spacing':'Show spacing')
}
commands.patternPage=where=>{
  const page=where==='back'?$('[data-pattern-list]'):where==='remove'?$('[data-pattern-decision]'):$('[data-pattern-detail]')
  for(const step of page.parentElement.children)step.inert=step!==page
  revealPage(page)
  page.querySelector(where==='cancel'?'.bay-row button':'button').focus({preventScroll:true})
}
commands.patternRemove=()=>commands.patternPage('remove')
commands.patternSet=state=>{
  const on=state==='on',button=$('[data-pattern-detail] .bay-row button')
  button.className='chunk '+(on?'danger':'primary')
  button.dataset.act=on?'patternRemove':'patternSet:on'
  button.innerHTML=icon(on?'trash':'plus')+(on?'Remove shortcut':'Add shortcut')
  $('[data-pattern-status]').textContent=on?'Shown':'Hidden'
  if(!on)commands.patternPage('cancel')
  else button.focus({preventScroll:true})
}

function typeAndSpacing(){
  const samples=family('font').map(([key,m])=>
    `<div><span class="${['HEADING','TITLE','DISPLAY'].includes(key)?'display-type':''}" style="font-size:${size(key)}px">${key[0]+key.slice(1).toLowerCase()}</span><b>${size(key)} px</b><small>${esc(m[5])}</small></div>`).join('')
  const weights=family('weight').map(([key])=>`<span style="font-weight:${size(key)}">${key} · ${size(key)}</span>`).join('')
  const ruler=(keys,property)=>`<div class="guide-ruler">${keys.map(k=>`<div><i style="${property}:${size(k)}px"></i>${k}<small>${size(k)} px</small></div>`).join('')}</div>`
  return text('Type scale','The stock interface uses Lilita One for short headings and Nunito for body text and controls. An active interface package can supply both faces. U.interface_text keeps technical values and tabular digits readable.')+
    card('',`<div class="guide-types">${samples}</div><div class="guide-weights">${weights}</div>`)+
    text('Gaps and insets','Use SM between a symbol and text, GAP for stacked rows and MD across a row. U.pad sets outer margins. U.sheet and U.plate own inner padding. Count each gap once.',
      ruler(['XS','SM','GAP','MD','LG','XL','XXL','SECTION'],'width'))+
    text('Rounded corners','Use R_SMALL for compact actions, R_CONTROL for fields and R_DIALOG for sheets. Keep the same outline through hover, focus and press.',
      ruler(family('radius').map(([k])=>k),'border-radius'))+
    text('Menus and dialogs','Separate menu choices and move one highlight with the pointer or arrow keys. Wrap instructions. Trim long filenames and show the full name on hover.',
      actions(find('All metrics','Metrics'),jump('Try menus','popups','more')))
}
function buttonGuide(){
  const presets=Object.entries(buttons).map(([key,parts])=>{
    const [pad,curve,type,ink]=parts
    const [, ,low,high]=metrics[key],height=size(key)
    return `<div><div><b>U.${key}</b><small>${height} px · ${low}–${high} px</small></div>
      <button class="chunk" data-do="try" aria-label="Try ${key}" style="min-height:${height}px;padding-inline:${size(pad)}px;border-radius:${size(curve)}px;font-size:${size(type)}px;--icon-size:${size(ink)}px">${icon('play')}Run</button>
      <small>${parts.map(k=>`${k} ${size(k)}`).join(' · ')}</small></div>`
  }).join('')
  return text('Button states','Raised actions and round buttons use U.BUTTON_OUTLINE. Choice tiles and HUD shortcuts use U.BUTTON_TILE_OUTLINE. Rounded outlines and bevels use the shared Outline smoothing setting. The bottom bevel and shadow flatten while pressed. Keyboard focus has its own ring. Disabled labels stay readable.',
      actions(action('Try a press','try','check','primary'),action('Secondary','try'),round('data-do="try"','Try an icon action','check'),'<button class="chunk" disabled>Unavailable</button>'))+
    text('Motion & states','Replay the easing curves and compare enabled, focused, pressed, selected, blocked and busy controls.',
      actions(jump('Motion & states','motion','clock')))+
    text('Button sizes','Choose U.primary, U.secondary, U.cancel or U.danger by intent. Start with U.ACTION for text actions, U.COMPACT in a dense row and U.HERO for a featured action. Keep controls on the same row the same height. For a text button with several states, pass all its translated labels to U.reserve_labels so the target stays in place. Dense, compact and toolbar actions share U.SMALL text. Reserve U.MINI for small nested tools. Each example shows its inset, radius, type and icon size in pixels.')+
    card('',`<div class="guide-recipes">${presets}</div>`)+
    text('Icon actions and confirmation',`U.round_btn uses the same label for the tooltip and accessible name. Keep round actions square. A standalone label prefers up to ${size('LIMIT')} px. Describe the consequence of a destructive action and focus its cancel button first.`,
      actions(action('Try confirmation','quit','power','danger'),action('Try with work open','quit_busy','clock'),find('Button widths','Metrics','width_')))
}
function fields(){
  return block(choices('weather','Choose one',['Clear','Rain','Snow'])+note('Try these live weather stamps on the bay.'))+
    block(toggle('wildlife','Wildlife','Use U.toggle for a saved preference. Call U.set_toggle with the confirmed value.'))+
    block(toggle('vsync','VSync','Managed by the game configuration.',true))+level('render','3D render scale',50)+block(fps())+
    text('Keep the choice in place','Open U.dropdown against the field, with a check on the current value. Flip the list above the field if it needs more space. Arrows move between choices, Enter selects and Esc closes the list.')+
    text('Slider tracks','Draw one continuous track. The fill ends under the center of the thumb, including near zero. Round only the outside ends of the track.')+
    text('Text fields','Use U.input for a line and U.text_box for paragraphs. Use a solid outline and give each field a label. If a multiline hint explains what to write, give the field a separate accessible name such as Message. Read-only values stay selectable. Explain errors and managed settings beside the field.',
      actions(jump('Form examples','forms','edit'),find('Field sizes','Metrics','field_')))
}
function navigation(){
  return text('Settings navigation',`Select a category from the sidebar or the title. Up and Down move focus, Home and End jump to either end and Enter opens the category. A full page is ${size('BOOK_WIDTH')} × ${size('BOOK_HEIGHT')} canvas px. The sidebar adds ${size('BOOK_NAV_WIDTH')+size('LG')} px when space permits. Use Q and E to switch chapters in this guide.`,
      actions(action('Open chapter list','chapters','list')))+
    text('Find a setting','On a Settings category, use Search settings or Ctrl + F. Type a name, use the arrow keys to choose a result and press Enter. The Launcher can also find settings. Desktop owns layouts, app shortcuts and the dock. Island HUD owns shortcuts, pocket placement and animation. Agent access lives with character rules in Agents.',
      actions(to('desktop_hud','Desktop','tiled'),to('island_hud','Island HUD','grid'),to('agents','Agents','agent')))+
    text('Keep your place','Use U.category and U.set_category for destinations. U.set_choice marks one of two to four choices. A detail page keeps its parent selected. Back returns to the previous page with its filter and scroll position. Keyboard users return to the control that opened the page.',
      actions(to('integrations','Integrations','group'),to('controls','Controls','keyboard')))+
    text('Game windows','Open Pockets with I. Open a drive directly or use the details action, right-click or Shift + F10 to find item actions. Use B to open Builder. Its catalog opens in a separate window. Right-click or press Shift + F10 to pin a piece. F1 and Skipper open the field guide in Settings → Controls.',
      actions(to('bag','Open Pockets','bag'),to('build','Build catalog','build'),to('help','Island controls','help')))+
    text('Builder selection','Drag across open ground or Shift-click pieces to select them. Ctrl + A selects every placed piece in the area. Choose a finish for the selected pieces and their paintable attachments. Ctrl + Z restores the previous finishes.',
      actions(to('builder','Try Builder selection','build')))+
    text('Scrolling surfaces','Use U.scroll for lists and pages. Give searchable directories a reserved scrollbar gutter so the search field and rows align even after filtering. Draw row focus inside the border when rows reach the scroll viewport edge.',
      actions(find('Scrollbar thickness','Metrics','scroll_thumb')))+
    text('Travel','Click the dock’s location badge to switch destinations from a small menu. Choose All locations or press T for the searchable Travel window. Visit a saved place directly from its row. The map, rename, and local controls appear next to the locations they apply to. Choose New location to open the scrollable type list.',
      actions(to('islands','Open Travel','location')))+
    text('Physical displays','Open Displays from Display & graphics. In a dedicated session, drag a monitor next to another and release to snap its edge into place. Use Tab to reach the display picker, placement arrows and coordinate fields. Apply positions saves the layout. Escape cancels a drag or returns to Display & graphics. If the current display disconnects or reports that it powered off, the island moves to an available display.',
      actions(act('Two displays','displaySample:2','desktop'),act('One display','displaySample:1','laptop')))+
    text('Extra display workspaces','Each display draws its island view, dock, Launcher and app windows together. Use + to open the Launcher and the workspace buttons to switch workspaces. Drag a title bar or top border across displays to move the running app with its Nooken frame. On an extra display, hold Super and drag with the left button to move or snap the window, or with the right button to resize it. Super + Left and Super + Right follow the local dock order. Super + Tab and Super + scroll cycle through occupied workspaces on that display. Use Move here or Super + Ctrl + Shift + an arrow key to move the focused app. If a display disconnects, its apps return to the game display.',
      actions(to('desktop','Try the game window frame','window'),to('dock_settings','Dock appearance','grid'),to('displays','Secondary display view','desktop')))+
    text('Live island camera','Extra displays start with a live view of the island. Right-drag to look, middle-drag to pan and scroll to fly. Each display saves its angle. Select Play here to glide toward the character and take control. The previous display returns to its own saved view. Island wallpaper and Solid color use the same game dock and launcher.')+
    text('Distance blur on NVK','On NVK Wayland, Distance blur is available in Full screen at High or Ultra quality. Nooken pauses the effect in desktop mode so the island colors stay stable, including when a display disconnects.')+
    text('High on integrated graphics','On Linux Forward+ integrated GPUs, High uses per-pixel lighting, two soft shadow cascades, and fewer 3D pixels. Distance blur is available at Ultra. The HUD and apps use the display’s full resolution.')+
    text('Item actions','Right-click an island object or point at it and press F to open its actions in a centered window. Tab moves between actions and Esc closes the window. On the Linux desktop, click a file or press E to open its default app inside Nooken.',
      actions(act('Try item details','item:trunk','cube'),act('Try file details','item:floor_notes','file')))+
    text('Web compasses','Paste a web address to save a compass. The site icon is printed around the globe and appears in Item details. The stock globe appears while artwork is unavailable. Research board cards show the site icon for a web reference or a pinned compass.',
      actions(act('Try a web compass','previewCompass','browser'),act('Try pinned links','previewLinkBoard','pin')))+
    text('Computer desktops','Click a computer or sit in front of it to open its menu. Resume windows is at the top when the computer has open or saved windows. Apps keep running when you return to the island. After restarting Nooken, Resume windows reopens the saved windows on that computer. Use All apps to find another app.',
      actions(to('computer','Open a computer','desktop'),act('Sit at a computer','computerSeat','laptop'),act('Choose a copy destination','computerTransfer','copy')))+
    text('Conference TV','Click the TV, choose Share screen, then select an open app window. Esc returns to the island. Open the TV again to stop sharing.',
      actions(act('Open Conference TV','conferenceTvExample:windows','desktop'),act('Empty window list','conferenceTvExample:empty','window')))+
    text('When the island is hidden','Indoors, invite the player outside to see the sky change. In Work Focus, explain how to restore the island view. Keep preferences available either way.')+
    text('Native Linux desktop','Open Computer settings from System, the sliders shortcut or Super + Esc. The Tray tab shows apps that publish tray icons in a Linux desktop session. In WSL, System still contains game preferences, updates, backups and Quit. Use Windows Settings for computer controls.',
      actions(to('connections','Wi-Fi','wifi'),act('Wi-Fi sign-in','nativeExample:wifi:signin','wifi'),
        act('No Bluetooth devices','nativeExample:bluetooth:empty','bluetooth'),
        act('Bluetooth pairing code','nativeExample:bluetooth:pairing','lock'),
        act('Empty system tray','nativeExample:tray:empty','grid'),act('One audio device','nativeExample:sound:single','volume'),
        act('AC power','nativeExample:power:ac','power'),act('One local account','nativeExample:accounts:local','person'),
        to('share_picker','Screen sharing','laptop'),to('file_picker','Linux file chooser','folder')))+
    text('USB drives','The USB stick icon stays at the edge of the screen while storage is connected, including when the dock hides. Click it and choose Open or Eject for the drive you want. Use the arrow keys and Enter in the menu, or Esc to dismiss it. Wait for the safe-to-unplug message after ejecting. In WSL, drives available only to Windows open in File Explorer.',
      actions(act('Connect one sample drive','previewDriveSample:1','disk_drive'),act('Connect two sample drives','previewDriveSample:2','disk_drive'),
        act('Connect a busy sample drive','previewDriveSample:1:busy','disk_drive'),
        act('Disconnect sample drives','previewDriveSample:0','close')))+
    text('First launch on Linux','Start a temporary trial or install the portable player to keep your saves and register a Fedora or CachyOS sign-in session with administrator approval. The tour opens after the island loads. Walk with WASD or arrow keys, turn with Q and R, and zoom with + and − or two-finger scrolling. Skipping the tour opens agent setup. Plugins are optional. The count includes choices below the visible rows. Scroll or press Tab to review them, then choose Enter island to reach the furnished village with a USB drive in the first pocket slot and your welcome items in Pockets.',
      actions(to('install_choice','First launch','play'),to('tutorial','Island tutorial','help'),to('tour_plugins','Choose plugins','group'),to('desktop_setup','Linux desktop setup','power')))+
    text('Linux lock screen','Choose a locker in Computer settings → Power. Enter your Linux account password to unlock. The game fades its audio and pauses until you return.',
      actions(act('Preview Nooken lock screen','previewNookenLock','lock')))+
    text('Settings backups','Create a sample backup while the island is open, or try the import and restore confirmation.',
      actions(act('Sample history','backupExample:sample','history'),act('Empty folder','backupExample:empty','folder')))+
    text('Game updates','System shows the game version and the running build revision. Restart stays behind a confirmation.',
      actions(to('system','Game updates','reload'),act('Checksum error','previewUpdateError','download')))+
    text('Hosted desktop defaults','In a session without a live workspace, Desktop opens these scoped Stock settings editors.',
      actions(to('window_settings_stock','Window layout defaults','tiled'),to('dock_settings_stock','Customize dock defaults','sliders')))+
    text('Leaving a screen','Use a chevron for a related page and a launch arrow for an external action. Keep Quit in System behind a confirmation. A temporary trial warns that quitting removes its island and saves. Tab moves focus and Esc goes back. On a gamepad, use the D-pad, A, B and shoulder buttons.')
}

const art=keys=>`<div class="guide-badges">${keys.map(k=>badge(k,k)).join('')}</div>`
let symbolQuery='',showAll=false
function symbolGrid(){
  const list=Object.keys(paths).filter(k=>k.includes(symbolQuery.trim().toLowerCase().replaceAll(' ','_')))
  const limit=12
  return `<div class="guide-glyphs">${list.slice(0,showAll?list.length:limit).map(k=>`<div>${icon(k)}<small>${esc(k)}</small></div>`).join('')}</div>`+
    (!list.length?hint('No symbols found. Try “camera” or “folder”.'):list.length>limit?
      act(showAll?'Show fewer':`Show all ${list.length} symbols`,'guideExpand',showAll?'up':'down'):'')
}
commands.guideExpand=()=>{
  showAll=!showAll
  $('#guide-symbols').innerHTML=symbolGrid()
  if(!showAll)$('#guide-symbols').scrollIntoView({block:'start'})
}
function symbolsAndLists(){
  return text('Ink symbols','Use U.glyph for a named line symbol. The game and preview share the same 24-unit Nooken paths. Keep the full hit area and give icon actions an accessible name.')+
    card('',search('Find a symbol','guide-symbols',symbolQuery),`<div id="guide-symbols">${symbolGrid()}</div>`)+
    text('App badges','Resolve illustrated badges with U.badge_texture. Use U.bind_icon to sample badges and line symbols in a shortcut, and keep their proportions.',
      art(['bag','board','browser','settings','watch']))+
    text('Rows and collections','Use one symbol, a flexible label and one trailing action. Choose U.ROW_SM through U.ROW_LG for rows and tile presets for galleries. Keep the selected row in place as content loads. Offer a next step for empty lists.',
      actions(jump('Lists & tiles','collections','list'),find('Row sizes','Metrics','row_')))
}
const attentionGaps={side:'Side gap',sky:'Sky gap',covered:'Covered'}
const groundActs={knock:'Foreground knocks',fairy:'Fairy bottle'}
const attentionStatus={...groundActs,umbrella:'Rain umbrella',balloons:'Balloon torch',wave:'Raised paw',waiting:'Waiting for space'}
const attentionDemo={gap:'side',rain:false,routine:'knock',turn:1}
const strikeDelay=()=>2.85+Math.random()*2.4+'s'
function attentionChoice(fresh=false){
  const {gap,rain,routine}=attentionDemo
  const available=gap==='covered'?[]:gap==='sky'?(values.motion?[]:['balloons']):
    [...(rain?['umbrella']:[]),...(values.motion?[]:Object.keys(groundActs)),'wave']
  attentionDemo.routine=!fresh&&available.includes(routine)?routine:available[0]||'waiting'
}
function refreshAttention(fresh=false){
  attentionChoice(fresh)
  const demo=$('[data-attention-demo]')
  if(!demo)return
  const {gap,rain,routine}=attentionDemo
  const scene=demo.querySelector('.attention-scene')
  if(scene.dataset.routine==='balloons'&&routine!=='balloons'&&!values.motion){
    const worker=getComputedStyle(scene.querySelector('.attention-worker'))
    scene.style.setProperty('--lift',worker.bottom)
    scene.style.setProperty('--column',worker.left)
    scene.dataset.landing=''
  }
  if(values.motion||routine==='balloons')delete scene.dataset.landing
  if(routine==='umbrella'&&(fresh||scene.dataset.routine!==routine))scene.style.setProperty('--wait',strikeDelay())
  if(fresh){scene.dataset.routine='';scene.getBoundingClientRect()}
  Object.assign(scene.dataset,{gap,routine})
  demo.querySelector('[role=status]').textContent=attentionStatus[routine]
  demo.querySelector('[data-act="attentionRain"]').setAttribute('aria-pressed',String(rain))
  for(const button of demo.querySelectorAll('[data-act^="attentionGap:"]')){
    button.setAttribute('aria-pressed',String(button.dataset.act===`attentionGap:${gap}`))
  }
}
document.addEventListener('animationend',event=>{
  const scene=event.target.closest('.attention-scene')
  if(!scene)return
  if(event.animationName==='cue-land'){
    delete scene.dataset.landing
    refreshAttention(true)
  }else if(event.animationName==='cue-dash'&&scene.dataset.routine==='umbrella')refreshAttention(true)
})
commands.attentionGap=gap=>{attentionDemo.gap=gap;refreshAttention()}
function fairyCall(event){
  if(event.animationName!=='fairy-call'||document.hidden||values.motion||attentionDemo.routine!=='fairy')return
  playSettingsSound('fairy',values.volume*values.effects/10000)
}
document.addEventListener('animationstart',fairyCall)
document.addEventListener('animationiteration',fairyCall)
commands.attentionRain=()=>{attentionDemo.rain=!attentionDemo.rain;refreshAttention()}
commands.attentionReplay=()=>{
  if(attentionDemo.gap==='side'&&!attentionDemo.rain&&!values.motion){
    const acts=Object.keys(groundActs)
    attentionDemo.routine=acts[attentionDemo.turn]
    attentionDemo.turn=(attentionDemo.turn+1)%acts.length
    refreshAttention()
  }else refreshAttention(true)
}
systemMotion.addEventListener('change',()=>queueMicrotask(()=>refreshAttention()))
function attentionExample(){
  attentionChoice()
  const {gap,rain,routine}=attentionDemo
  const {portraits}=gameData.agentRules
  const theme=values.theme===0||values.theme===2&&systemDark.matches?'dark':'light'
  const layers={
    letters:'attention_knock.letters',outline:'attention_knock.ink',cloth:'attention_umbrella.cloth',
    trim:'attention_umbrella.trim',panel:'attention_umbrella.panel',rib:'attention_umbrella.frame',flame:'attention_umbrella.ember',
    bolt:'attention_umbrella.bolt_fringe',corona:'attention_umbrella.corona',spark:'attention_umbrella.spark',
    soot:'attention_umbrella.smoke',vapor:'attention_umbrella.vapor',lagoon:'attention_balloons.lagoon',sun:'attention_balloons.sun',
    berry:'attention_balloons.berry',torch:'attention_balloons.light',
    gold:'attention_fairy.gold',honey:'attention_fairy.honey',ink:'attention_fairy.ink',glass:'attention_fairy.glass',
    petal:'attention_fairy.cream',mint:'attention_fairy.mint',cork:'attention_fairy.cork',iris:'attention_fairy.iris',
  }
  const colors=Object.entries(layers).map(([key,value])=>`--cue-${key}:${resolve(role(value,theme),theme)}`).join(';')
  const sample=`<div data-attention-demo>
    <div class="attention-scene" data-gap="${gap}" data-routine="${routine}" style="${esc(colors)};--wait:${strikeDelay()}" aria-hidden="true">
      <div class="attention-worker"><img src="${portraits.axolotl}" alt="">
        <i class="attention-paw"></i>
        <div class="fairy-vial"><i></i></div>
        <div class="fairy-sprite"><i></i><b></b></div>
        <div class="attention-knocks"><b>KNOCK!</b><b>KNOCK!</b><b>KNOCK!</b></div>
        <div class="attention-umbrella"><i></i><b></b><em></em>
          <svg class="attention-bolt" viewBox="0 0 100 140" preserveAspectRatio="none" fill="none" stroke-linejoin="round">
            <path d="M77 0 59 26 62 32 45 46 49 54 30 77 48 79 37 93 55 106 49 115 53 120 50 140"/>
            <path d="M45 46 23 55 27 60 5 83M48 79 67 75 73 87 83 86 98 99M55 106 76 113 73 119 87 128"/>
          </svg>
        </div>
        <div class="attention-balloons"><i></i><i></i><i></i></div><i class="attention-lamp"></i><i class="attention-torch"></i>
      </div><div class="attention-window"><i></i></div>
    </div>
    <div class="attention-options actions">${Object.entries(attentionGaps).map(([id,label])=>
      button(label,`data-act="attentionGap:${id}" aria-pressed="${id===gap}"`)).join('')}
      ${button('Rain',`data-act="attentionRain" aria-pressed="${rain}"`)}
      ${act('New request','attentionReplay','reload')}</div>
    <p role="status">${attentionStatus[routine]}</p></div>`
  return text('Agent attention','Workers walk into view and repeat a cue while it fits. Use New request to alternate between knocking and releasing a fairy. The fairy calls “Hey, listen!” as it flies out of the bottle. Try rain for an umbrella, or leave sky open for a wave and SOS. Moving the window brings the worker straight down before another walk.',sample)
}
function hud(){
  return text('Island shortcuts',`The top column starts below Settings. The bottom column grows upward. When a corner runs out of room, More shows all its shortcuts with names below the icons. Click the name or icon to open a shortcut. Use Tab or the arrow keys to move, Home or End to jump to the first or last shortcut, and Enter to open it. Page Up and Page Down switch pages. Esc or a click outside closes the grid and returns focus to More.`,
    art(['bag','watch','launcher','editor','devices','find'])+actions(to('hud','Open island','island'),to('hud_shortcuts','Edit HUD','edit')))+
    text('Edit shortcuts','Choose Settings → Island HUD → Edit HUD, or right-click a shortcut or More to edit that corner. With the keyboard, focus the button and press Shift + F10. On a Linux app shortcut this opens the app’s keyboard shortcut editor. Search the catalog to add or move a shortcut. Use the arrows to change its order. Icon size and Icon circles apply to both corners.')+
    text('Hover and focus','In stock Dark appearance, a shortcut lightens under the pointer and keeps its navy rim. Reach it with the keyboard to see the focus outline.')+
    text('HUD spacing','In System → Stock settings, search for “HUD spacing” to adjust the shortcuts, widgets, numbered pockets and dock. Where available, −1 follows the automatic layout. Zero removes the space. Choose Apply and return to the island to see the result.',
      actions(to('config','Stock settings','sliders'),find('Spacing defaults','Settings','HUD spacing')))+
    text('Drop and build from Pockets','Item artwork follows the shape of its numbered slot. Drag an item from Pockets or a numbered slot to the ground or floor. Keep the whole footprint inside the gold boundary. Files stay where they land. Furniture lands as a parcel. Click the parcel or point at it and press E to open Builder. Click again to place the full-size piece. R rotates it, and Esc returns to the island with the parcel in place.',
      actions(to('bag','Open Pockets','bag')))+
    text('Place furniture along walls','In Builder, put a Panel wall on open ground. Pick Oak shelves and point at the ground on either side of the wall. The shelves line up with the wall and face away from it. Hold Alt for free placement or press R to choose the current piece’s angle.',
      actions(to('builder','Open Builder','build')))+
    text('HUD widgets','Reserve the lower left for widgets. Hover to reveal the collapse button and use the shortcut tile to bring the widgets back. Drag the edge to resize or use its arrow keys. Drag a widget to reorder it or use Alt + Up and Alt + Down. Right-click a widget or press Shift + F10 while it has focus to edit the widget column.')+
    text('Printer readings','The Snapmaker U1 widget shows the current job, status and reported progress. Widen the column for the printer illustration and job details. Hover or focus the widget for filament colors, or open the camera with the camera button.')+
    text('Watch readings','Choose readings in the Watch plugin settings. The bars and gauge glide to each new reading. Reduce motion updates them instantly. The gauge follows up to four selected readings and moves out of the way on narrow cards.',
      actions(to('watch_settings','Watch settings','clock'),find('Widget sizes','Metrics','widget_')))+
    text('Feedback',`Toasts look for clear space above the numbered pockets or beside open panels. A notification waits for room on the screen. A short toast stays for ${stock('ui.motion.toast_seconds')} s and a long one for ${stock('ui.motion.long_toast_seconds')} s. Both fade in place. Keep decisions and recovery actions on screen. Return focus after dismissal.`,
      actions(action('Try a message','try','bell'),jump('Popups','popups','more')))+
    text('Trial app notice','In the Mac and Windows demos, choosing an app or pressing F8 opens a dialog explaining which apps the Linux edition can manage. Dismiss it to return to the island or the same computer.',
      actions(action('Apps and windows','trial_apps','desktop')))+
    block(toggle('motion','Reduce motion','Respect zero duration in U.seconds. Keep a still weather cue.'))+
    attentionExample()+
    text('Agent menu','Right-click an agent to open its menu at the pointer. Open the conversation, assign a character, follow, settle, snooze or archive. A helper can link to the parent conversation. A failed task only shows its remaining actions.',
      actions(to('worker_menu','Agent menu','agent'),to('worker_helper','Helper menu','agent'),to('worker_failed','Failed task menu','error')))+
    text('Location','The dock shows the current place first in its quick switcher. The island has a palm tree, Office has a violet badge with an office building, and the Moon has a slate badge. Choose All locations to see each named instance. In an app view, click the badge to return, or right-click it or press Shift + F10 while it has focus to open the switcher. Use the arrow keys to move, Enter to select and Esc to dismiss. On a narrow dock the artwork stays visible when the name is hidden. In Office, choose Local controls next to your current office in Travel to pick a floor or change its curtains.',
      actions(to('hud','Try the dock','location'),to('office_settings','Office settings','work')))+
    text('Moon','Choose Visit beside a Moon base in Travel. From the open island, the rocket banks away from Earth as the Moon grows into view ahead. On the way home, the rocket turns toward Earth and breaks through clouds over the island. From the Office, use the teleport pad. Watch the two comet trails from the landing site, or enter the habitat through its airlock. Choose Local controls beside your current base to return to its landing site or build with the Moon collection.',
      actions(to('hud','Try the dock','location'),to('moon_settings','Moon settings','moon')))+
    text('Lunar rover','Click the rover or press E to board. Use W or Up Arrow to drive forward, S or Down Arrow to reverse, and A/D or Left/Right Arrow to steer. Press E or Esc to park and get off. Drive over rocks and slopes beyond the build belt. Press a movement key in the preview to watch a drive into the highlands. In the game, Reduced motion hides the dust and keeps the tracks.',
      actions(act('Try the rover','previewMoonRover','location')))+
    text('Dock and windows','The dock shows each workspace with open apps. The active workspace has a bold name or number with a short underline. Select it to rename the workspace, toggle Focus mode, review keyboard shortcuts or customize the dock and window layout. Entering Work Focus releases the island controls as they slide away. An empty workspace opens the Launcher. Esc returns to the island. Super + Left and Super + Right cycle through windows in dock order. Compact marks the active app with an underline. Windows keep their own names. When tiled windows in More share a title, a small map shows which tile each one occupies. Right-click a running app or press Shift + F10 on its dock button for window actions. Esc closes a menu and returns focus to its button.',
      actions(to('desktop','Work Focus','desktop'),find('Dock sizes','Settings','desktop.dock')))+
    text('Customize dock','Drag a row to reorder it or move it between lists. Applications places every window from the active workspace, including minimized windows. Move it to Hidden to remove their dock buttons. Choose whether to show app titles. A Divider separates visible controls in one group. A Splitter starts a separate outlined group.',
      actions(to('dock_settings','Customize dock','sliders')))+
    text('Window appearance','App windows start titleless with a 4 px black border, 12 px rounded corners, and shadows off. Move to the upper corner to reveal Minimize, Maximize or Restore, and Close. Super + W also closes the focused app. Close the last visible window in a workspace to return to the game. Choose Windows and the Floating layout, then drag a window to an edge to see it settle into place. Drag it away to restore its previous size. Super + Shift + Esc restores a maximized window.',
      actions(to('window_appearance_stock','Window appearance','window_restore')))+
    text('Screenshots on Linux','On native Linux, press Super + Shift + S to freeze the game view. Drag to select an area or click once for the whole view. Esc or a right click cancels immediately. Drag the preview from the lower right into a window to paste the PNG, or onto the island to place it. The destination app keeps keyboard focus.',
      actions(to('controls','Controls','keyboard')))+
    text('Window motion','Try switching layouts while windows are moving. Each window starts the next move from where you see it. In Niri, scroll to bring another column into view. Dragging follows your pointer. Return time in HUD animation controls how long windows take to settle. Choose Instant or turn on Reduce motion to skip transitions.',
      actions(to('hud_animation','HUD animation','play')))
}
function pluginGuide(){
  const interfaces=text('Interface themes','Try Neutral UI for shadcn-style controls and Geist. Open Settings to see the labeled sidebar or narrow the window to use the category picker.',
    actions(...interfacePlugins.map(({themeId,label})=>button('Preview '+label,
      `data-act="previewInterface:${themeId}" aria-pressed="${activeInterfaceId()===themeId}"`,'paint',activeInterfaceId()===themeId?'primary':'')),
      to('settings','Settings','settings'),to('hud','Island HUD','island')))+
    hint('In Nooken, choose Settings → Integrations → Plugins → Install from ZIP. Select the theme, then enable it. The installer checks dialog and button contrast in both appearances.')
  return text('Browse plugins','Search by name, publisher or ID. Paste a catalog link or install command to review it. View on web opens the listing. Check the included version and access before enabling an extension. Downloaded ZIPs stay disabled until you approve them in Settings.',
      actions(to('plugin_catalog','Browse plugins','find','primary')))+
    interfaces+text('One settings page per plugin','Open Integrations, then Plugins. Search by the name you see, the original package name or its ID. Press Enter to open the first match. Each plugin lists its version and the earliest compatible game version. Nooken blocks incompatible installs and keeps existing packages disabled until their requirements are met. The host draws plugin controls with Paint.',
      actions(to('plugins','Plugins','group','primary'),to('devices','Devices','desktop')))+
    text('Tailscale widget','Enable Tailscale in Plugins. The widget shows your connection, IP and other devices online. Open it to search for a device, copy an address, use Taildrop or open SSH. Narrow layouts keep the connection state. Show widget and Edit HUD share one setting. The preview uses sample devices.',
      actions(to('tailscale_settings','Tailscale settings','link'),to('tailscale','Open Tailscale','eye')))+
    text('Playable characters','Install and enable a character ZIP in Plugins. The installer checks all 26 required animation clips in each playable model and lists any missing clips. Open the installed plugin, select Preview next to its character and choose Play as character. Nooken restores your saved character when its package is enabled again.',
      actions(to('player_characters','Preview Kitt','person')))+
    text('Gideon Bay','A bundled place plugin set for the Gideon Bay ZIP: a seaside town with the Atrium office, a park, vehicles, a piano and screens that take apps and photos. Read its chapter for the town map, the office screens and the garage.',
      actions(to('guide-gideon-bay','Gideon Bay chapter','travel'),to('atrium_map','Town map','location')))+
    text('Hermes Agent','Install the Hermes Agent ZIP to bring a Hermes visitor to the island.',
      actions(to('guide-hermes','Hermes Agent guide','agent')))+
    text('Shared Objects','Ask an agent to import a 3D piece or collection through Nooken MCP. New collections appear in the Build catalog and Builder while the island stays open. Search by the piece or collection name. The preview includes a sample Harbor Workshop collection.',
      actions(to('build','Build catalog','build')))+
    text('Walking paths','In the game, hold the left mouse button on open ground and drag to draw a walking line. Add-ons can request access to the completed pointer stroke and play a sound effect.')+
    text('Shared theme ZIPs','Neutral UI supplies colors, fonts, symbols, layouts and Paint recipes for controls such as buttons and fields. Move the pointer over an action to see its hover state. Disable or remove a theme to restore the underlying appearance. Game configuration overrides take precedence.')+
    text('Devices','Open Devices from Settings → Integrations. The left panel lists devices and the right panel shows the selected device’s controls, pairing forms and links. The filter and scroll position stay in place when you switch devices. On narrow screens use Back or Esc to return to the list.')+
    card('Built-in controls',`<pre>const U = preload("res://ui/paint.gd")

var row := U.row(parent, U.SM)
U.txt(row, name, U.BODY, U.INK)
U.button(row, "Run", run, U.MINT,
    U.PINE, "play", U.COMPACT)</pre>`,
      hint('Pass named metrics directly to Paint. For custom drawing, call U.watch_draw(self) once and use U.px(U.MD) and U.foreground(U.INK) inside _draw(). Use U.bind_color for persistent properties.'))+
    card('Player overrides',hint('Edit game.local.toml beside game.toml. Remove a key to use the enabled theme or stock value.'),
      `<pre>[ui.metrics]
button_compact = 40
space_gap = 12
radius_control = 12

[ui.palette.dark]
pine = "$focus_accent_dark"</pre>`,
      hint('Use [ui.palette.dark.plugins.example.notes] with the installed plugin ID for a scoped override. Local colors take priority over theme packages and author colors. Missing roles inherit from the host. A role ending in _pressed also applies while the pointer stays over the pressed button.'))+
    text('Before shipping','Check both appearances, large type and compact windows. Bound controls refresh within about a second. Reopen views that cache text or layout. This preview uses sample data and resets on reload.',
      actions(to('config','Stock settings','list'),to('agents','Agents','agent')))
}
// Gideon Bay: the bundled Atrium plugins that run while the Gideon Bay ZIP's place is open.
function gideonBayGuide(){
  return text('Gideon Bay','Install the Gideon Bay ZIP in Settings → Integrations → Plugins and enable it. It adds one buildable place, its playable characters and Builder collections. Choose Gideon Bay in the dock’s location badge or in Travel. The bundled Atrium plugins below only act there, and each can be turned off in Plugins.',
      actions(to('plugins','Plugins','group','primary'),to('islands','Travel','location')))+
    text('Town map','Press N, or choose Town map in the HUD, to open the map. Search for a place or plot, then choose Walk or Go there to set a route. A small travel card shows the next turn while a route is set; it hides indoors. Below 900 px wide the chart stacks over the list. Esc closes the map and keeps the route.',
      actions(to('atrium_map','Town map','location','primary')))+
    text('Office screens','The office board, the lounge projector and the studio display show an open app window or a photo from the island. Click a screen, or press E beside it, to choose what it shows. You can also drag a window by its title, or a photo from the island, onto a screen. Empty state: the chooser says Off and lists the open windows and photos. A window stops showing when its app closes. Nothing is read from outside Nooken.',
      actions(to('atrium_office_screen','Lounge projector','video_camera','primary'),to('atrium_board_screen','Office board','board')))+
    text('Vehicles and the garage','Walk to a car, helicopter or plane and press E to get in or out. W A S D drive or steer; Space climbs in an aircraft, and E in the air flies home and lands. The banner shows each vehicle’s controls. People step aside, and vehicles stop at the place’s buildings, rocks and water.',
      actions(to('garage','Garage','travel','primary')))+
    text('Piano, park and characters','P walks to the piano and sits; A to K play notes, T plays the tune and Esc stands up. In the park, sit on benches, use the swings and slides, and the toilets. Z switches to the next character you can play; the others stay where you left them. Playable characters in Settings lists them, calls one over and changes outfits. K draws or sheathes the practice sword for the character who carries it.',
      actions(act('Playable characters','showBayCast','person')))+
    text('Keyboard','N town map · P piano · K sword · Z next character · E use, get in or out · W A S D walk or drive · Shift run · Space climb in an aircraft · Esc close. These keys only act in Gideon Bay, and only when no app has the keyboard. Keyboard shortcuts in Settings lists Z, P and K.',
      actions(to('keys','Keyboard shortcuts','keyboard')))+
    text('Gideon floor','The read-only Gideon floor and station pages are hidden in the game: G does nothing and the button stays off until a separate plugin supplies the data. Their pages here document the layout only.',
      actions(to('atrium_floor','Gideon floor','board'),to('atrium_station','Station','list')))
}
// Build the search index on first use. Palette keys can have different sources
// and values for light and dark, including a per-theme $color override.
function buildIndex(){
  const items=[]
  const add=(group,key,detail,pair)=>{
    items.push({group,key,detail,pair,terms:[group,key,detail,...pair].join(' ').toLowerCase()})
  }
  for(const [name,[key,value,min,max,scale,use]] of Object.entries(metrics)){
    const unit=key.startsWith('weight_')?'':' px'
    add('Metrics','ui.metrics.'+key,`U.${name} · ${use} · ${min}–${max}${unit}${scale?' · '+scale+'_scale':''}`,[value+unit])
  }
  const colors=new Set(),palette=new Set()
  for(const r of stockRows){
    if(r.section.startsWith('ui.colors'))colors.add('$'+r.key)
    if(r.section.startsWith('ui.palette.'))palette.add(r.path.split('.').slice(3).join('.'))
    if(r.section==='desktop.dock'||/^ui\.(sizing|motion|loading|hud|watch|tailscale)$/.test(r.section)){
      const range=r.section==='ui.sizing'?' · '+scaleBounds[r.key].join('–'):''
      add('Settings',r.path,r.desc+range,[r.initial])
    }
  }
  for(const key of colors)add('Colors',key,'ui.colors.'+key.slice(1),modes.map(m=>resolve(key,m)))
  for(const key of [...palette].sort()){
    const source=modes.map(m=>`${stock(`ui.palette.${m}.${key}`)===undefined?'shared':m} ${role(key,m)??'—'}`)
    add('Roles',key,'ui.palette · '+[...new Set(source)].join(' / '),modes.map(m=>resolve(role(key,m),m)))
  }
  return items
}
const groups=['All groups','Metrics','Colors','Roles','Settings']
let variables,query='',offset=0,group=0
function results(){
  variables??=buildIndex()
  const terms=query.toLowerCase().trim().split(/\s+/)
  const matches=variables.filter(r=>(!group||r.group===groups[group])&&terms.every(word=>r.terms.includes(word)))
  const count=matches.length,limit=gameData.stockPageSize
  const controls=`<div class="guide-pager">${round('data-act="guidePage:-1"'+(!offset?' disabled':''),'Previous results','left')}
    <span role="status">${count?`${offset+1}–${Math.min(offset+limit,count)} of ${count}`:'No matching variables'}</span>
    ${round('data-act="guidePage:1"'+(offset+limit>=count?' disabled':''),'Next results','right')}</div>`
  const entries=matches.slice(offset,offset+limit).map(({key,detail,pair})=>
    `<li><div><b>${esc(key)}</b><small>${esc(detail)}</small></div>
    <div>${pair.map((v,i)=>`<div>${pair.length>1?`<small>${i?'Dark':'Light'}</small>`:''}${paintValue(v)}</div>`).join('')}</div></li>`).join('')
  return controls+(entries?`<ul class="guide-results">${entries}</ul>`:hint('Try a Paint name, a TOML key or a hex color.'))
}
function refreshResults(){
  $('#guide-results').innerHTML=results()
  content.scrollTop=0
}
commands.guidePage=direction=>{
  offset+=Number(direction)*gameData.stockPageSize
  refreshResults()
  const next=content.querySelector(`[data-act="guidePage:${direction}"]:enabled`)||content.querySelector('.guide-pager button:enabled')
  next?.focus({preventScroll:true})
}
const find=(label,group='',term='')=>act(label,`guideFind:${group}:${term}`,'find')
commands.guideFind=(name,term)=>{
  values.guideGroup=Math.max(0,groups.indexOf(name))
  query=term
  offset=0
  go('guide-variables')
  content.querySelector('[data-filter=guide-vars]').focus({preventScroll:true})
}
function variableIndex(){
  if(group!==(values.guideGroup||0)){group=values.guideGroup||0;offset=0}
  return `<div class="bay-sticky guide-filter">${search('Search name, value or description','guide-vars',query)}
    ${pick('guideGroup','Stock values',groups)}</div>`+
    `<div id="guide-results">${results()}</div>`+
    text('Reading the values','Metrics use whole canvas pixels at 100% scale. Bounds apply before scaling. Weights and outlines stay unscaled. A zero corner scale gives square corners. Invalid types fall back to the stock value.',
      actions(to('config','Try stock settings','list')))
}
content.addEventListener('input',event=>{
  const field=event.target
  if(field.dataset.filter==='guide-vars'){
    query=field.value
    offset=0
    refreshResults()
  }else if(field.dataset.filter==='guide-symbols'){
    symbolQuery=field.value
    showAll=false
    $('#guide-symbols').innerHTML=symbolGrid()
  }
})
function hermesGuide(){
  return text('Install Hermes Agent','Open Plugins and choose Install from ZIP. In Hermes settings, review dependency setup for the Ubuntu packages and official publisher instructions. Enable Hermes Agent, then select her on the island or use Run to open her Webapp.',
    actions(to('plugins','Plugins','group','primary'),to('hermes_settings','Hermes Agent settings','settings')))+
  text('Meet Hermes','Click the visitor or press E nearby to open the official Webapp in the hosted Linux or WSL browser. Hermes approaches for setup and when a run needs your input. The local observer supplies the Thinking, Using a tool and Writing a reply states and shows delegated helpers as visitors.',
    actions(act('Show first setup','hermesSetup','agent'),act('Show sample activity','hermesActivity','agent')))+
  text('Access and controls','The plugin reads activity from the local Hermes companion and opens its configured dashboard when you select the command. Disable it to remove Hermes and her helpers. The settings and commands use the shared Paint controls, including the keyboard focus ring and compact settings navigation.',
    actions(to('guide-buttons','Buttons & states','pointer'),to('guide-navigation','Navigation','list')))
}

const pages={
  guide:materials,'guide-composition':composition,'guide-type':typeAndSpacing,'guide-buttons':buttonGuide,'guide-fields':fields,
  'guide-navigation':navigation,'guide-symbols':symbolsAndLists,'guide-hud':hud,
  'guide-plugins':pluginGuide,'guide-hermes':hermesGuide,'guide-gideon-bay':gideonBayGuide,'guide-variables':variableIndex
}
return ()=>`<div class="bay-page guide-page">${pages[chapterIds[page]]()}
  <div class="row pagefoot"><button data-do="prev">${icon('left')}Previous</button>
    <span class="bookmark">${page+1} / ${chapters.length}</span><button data-do="next">Next${icon('right')}</button></div></div>`
})()
