#!/usr/bin/env python3
"""Run the game UI preview in an isolated, offline Chromium process."""
import argparse
import json
import tempfile
import time
from pathlib import Path

from scripts.ui_pixels_browser import Page, chromium, find_browser
from scripts.ui_preview import PREVIEW, script_json


# Same-origin srcdoc keeps the game viewport exact even when the browser reserves
# space for its window frame. Control the preview through its ordinary DOM events.
HARNESS = r"""<!doctype html><meta charset="utf-8"><iframe></iframe>
<script>
const frame = document.querySelector('iframe')
function finish(report) {
  const result = document.createElement('pre')
  result.textContent = JSON.stringify(report)
  document.body.replaceChildren(result)
}
frame.onload = async () => {
  const win = frame.contentWindow, doc = frame.contentDocument
  const errors = win.previewErrors || []
  const check = (ok, message) => { if (!ok) throw Error(message) }
  try {
    check(!errors.length, 'The preview failed during startup')
    const bay = win.eval('bay')
    const stockPlugins = win.eval('plugins.filter(p=>p.startup && values[p.key]).map(p=>p.startup).sort()')
    check(JSON.stringify(stockPlugins) === JSON.stringify(['moon','office','visor','watch']),
          'Only the four requested plugins start enabled')
    // Route and control coverage needs these opt-in features.
    win.eval("Object.assign(values,{printerPlugin:true,homePlugin:true,tailscalePlugin:true,hermesPlugin:true})")
    const offlineAsset = url => Boolean(url) && ['file:', 'data:'].includes(new URL(url, doc.baseURI).protocol)
    const fonts = await doc.fonts.load('700 18px Bay')
    check(fonts.length && fonts.every(font => font.status === 'loaded'), 'The preview loads its local body font')
    const gameBadge = new win.Image()
    gameBadge.src = win.eval('gameData.badges.game')
    await gameBadge.decode()
    check(gameBadge.naturalWidth > 0, 'The preview loads the game badge')
    const get = selector => {
      const el = doc.querySelector(selector)
      check(el, 'Missing ' + selector)
      return el
    }
    function input(selector, value) {
      const field = get(selector)
      field.value = value
      field.dispatchEvent(new win.Event('input', {bubbles:true}))
    }
    function keydown(target, key, shiftKey=false) {
      target.dispatchEvent(new win.KeyboardEvent('keydown', {key, shiftKey, bubbles:true, cancelable:true}))
    }
    function contextmenu(target) {
      target.dispatchEvent(new win.MouseEvent('contextmenu', {button:2, bubbles:true, cancelable:true}))
    }
    function appearance(dark) {
      if (doc.body.classList.contains('dark') !== dark) get('#theme').click()
      check(doc.body.classList.contains('dark') === dark, 'Appearance did not switch')
    }
    function placementTags() {
      const choose = (group, kind) => {
        get(`.builder-tabs [data-act="builderGroup:${group}"]`).click()
        get(`.builder-pieces [data-build-piece="${kind}"]`).click()
      }
      const aim = (x,y,click=false) => {
        const ground = get('.builder-ground'), rect = ground.getBoundingClientRect()
        const point = {clientX:rect.left+rect.width*x,clientY:rect.top+rect.height*y,bubbles:true}
        ground.dispatchEvent(new win.PointerEvent('pointermove',point))
        if (click) ground.dispatchEvent(new win.MouseEvent('click',{...point,detail:1}))
      }
      for (const [width,height] of [[1920,1080],[580,654]]) {
        frame.width=width
        frame.height=height
        for (const dark of [false,true]) {
          appearance(dark)
          bay.go('builder',true)
          choose('Garden','water')
          get('[data-act="buildFinish:0"]').click()
          aim(.52,.44,true)
          check(get('.terrain-stamp'),'The Stream brush leaves a visible sample')
          choose('Homeware','plant')
          aim(.52,.44,true)
          check(get('.build-preview[data-blocked]')&&get('.builder-instruction').textContent.includes('in water')&&
            !doc.querySelector('.builder-object[aria-label="Potted palm"]'),'A palm cannot be placed in a stream')
          choose('Garden','stepping_stones')
          aim(.52,.44,true)
          check(get('.builder-object[aria-label="River steps"]')&&!doc.querySelector('.build-preview[data-blocked]'),
            'River steps can land at the same spot')
          get('[data-act="buildHistory:undo"]').click()
          get('[data-act="buildHistory:undo"]').click()
        }
      }
    }
    function tutorial() {
      bay.go('controls',true)
      get('#content [data-go=tutorial]').click()
      const step = () => get('.tutorial-demo').dataset.lesson
      const advance = () => get('[data-act=tutorialAction]').click()
      keydown(doc.body,'F1')
      check(step()==='walk','Replay starts on the island with unrelated shortcuts guarded')
      const field=()=>get('.tutorial-demo')
      const completed=()=>!!doc.querySelector('.tour-meter')&&get('.tour-meter b').textContent==='Done'
      const pointer=(el,type,button,x,y)=>el.dispatchEvent(new win.PointerEvent(type,{button,clientX:x,clientY:y,bubbles:true,cancelable:true}))
      const drag=(target,button,dx,dy)=>{
        const box=target.getBoundingClientRect(),x=box.left+box.width/2,y=box.top+box.height/2
        pointer(target,'pointerdown',button,x,y)
        pointer(field(),'pointermove',button,x+dx,y+dy)
        pointer(field(),'pointerup',button,x+dx,y+dy)
      }
      const hold=(key,time)=>{
        const down=new win.KeyboardEvent('keydown',{key,bubbles:true,cancelable:true})
        const up=new win.KeyboardEvent('keyup',{key,bubbles:true,cancelable:true})
        Object.defineProperty(up,'timeStamp',{value:down.timeStamp+time})
        doc.body.dispatchEvent(down)
        doc.body.dispatchEvent(up)
      }
      const wheel=deltaY=>field().dispatchEvent(new win.WheelEvent('wheel',{bubbles:true,deltaY}))
      const arrows=(selector,...directions)=>{
        const cues=[...doc.querySelectorAll(selector+' [data-direction]')]
        check(cues.length===directions.length&&cues.every((cue,i)=>
          cue.dataset.direction===directions[i]&&win.getComputedStyle(cue).rotate==='none'),
          'Upright arrow artwork for '+directions.join(' and '))
      }
      field().click()
      check(step()==='walk'&&!completed(),'Walking elsewhere keeps the same pin')
      get('.tour-destination').click()
      check(completed()&&step()==='walk','Arrival waits for Continue')
      advance()
      arrows('.tour-directions','left','right')
      contextmenu(get('.tour-gesture'))
      drag(get('.tour-gesture'),2,3,60)
      check(step()==='orbit'&&!completed(),'A right click or pitch alone cannot complete the drag')
      drag(get('.tour-gesture'),2,155,0)
      check(completed(),'Enough horizontal travel and release complete the mouse lesson')
      advance()
      check(get('.tour-lesson.inset .tour-cap.demo img')&&!doc.querySelector('.tour-card footer .tour-cap'),
            'The illustrated key press belongs inside the green lesson strip')
      const keyFace=get('.tour-cap>span svg').getBoundingClientRect(),keySocket=get('.tour-cap').getBoundingClientRect()
      const glove=get('.tour-cap.demo img').getBoundingClientRect()
      check(keyFace.width>=keySocket.width*.9&&keyFace.height>=keySocket.height*.72&&
            glove.top>=get('.tour-lesson.inset').getBoundingClientRect().top-2,
            'The key face fills its socket and the glove stays inside the lesson strip')
      arrows('.tour-cap.demo','left')
      hold('q',40)
      check(step()==='keys'&&!completed(),'A tap cannot finish keyboard practice')
      hold('q',420)
      check(!completed()&&get('.tour-cue').textContent.includes('R'),'Practice both directions')
      arrows('.tour-cap.demo','right')
      hold('r',420)
      check(completed(),'Holding the second key completes keyboard practice')
      advance()
      arrows('.tour-directions','up','down')
      wheel(-120)
      check(!completed(),'A single wheel event cannot pass')
      wheel(-120);wheel(120);wheel(120)
      check(completed(),'Zoom out to the original view')
      advance()
      for (const id of ['bag','file','parcel','build','app_library']) {
        check(step()===id,'Expected lesson '+id)
        if(id==='file'||id==='parcel'){
          const sample=get('.tour-sample'),box=sample.getBoundingClientRect(),area=field().getBoundingClientRect()
          drag(sample,0,area.left+area.width*.58-box.left-box.width/2,area.top+area.height*.4-box.top-box.height/2)
          if(id==='parcel'){
            arrows('.tour-drop','down')
            get('.tour-drop').click()
            get('.builder-ground').click()
          }
          check(completed(),'Practice placement for '+id)
        }else{
          advance()
          if(id==='build'){
            keydown(doc.body,'Escape')
            check(step()==='build'&&!completed(),'Cancelling Builder keeps the lesson')
            advance()
            get('.builder-ground').click()
          }
        }
        advance()
      }
      check(step()==='browser','All apps leads to window practice')
      advance()
      advance()
      check(doc.querySelectorAll('.tour-window').length===2,'The practice desktop has two windows')
      advance()
      check(step()==='niri' && get('.tour-desktop.tiled'),'Tiled leads to Niri')
      check(get('.tour-card footer kbd')&&!doc.querySelector('.tour-card footer .tour-cap'),
            'The action row retains a compact shortcut label')
      advance()
      const focus = () => get('.tour-window[data-focused=true] header').textContent
      const before = focus()
      doc.body.dispatchEvent(new win.KeyboardEvent('keydown',{key:'F8',ctrlKey:true,bubbles:true,cancelable:true}))
      check(step()==='return' && focus()!==before,'The alternate shortcut switches focus in Niri')
      advance()
      keydown(doc.body,'Escape')
      check(doc.body.dataset.view==='settings' && get('#content [data-go=tutorial]'),'Esc opens Controls with a replay action')
      keydown(doc.body,'Escape')
      if(step()==='visor')advance()
      check(step()==='agent_setup'&&!doc.querySelector('[data-act=tutorialAction]'),
            'The agent lesson waits for a provider')
      const providers = [...doc.querySelectorAll('.tour-provider-picks button')]
      check(providers.length===7 && providers.every(p=>offlineAsset(p.querySelector('img')?.src)&&p.getAttribute('aria-label')),
            'Seven named application icons are available offline')
      get('[data-act="chooseTourAgent:copilot"]').click()
      check(get('[data-act=tutorialAction]').textContent.includes('Install GitHub Copilot'),
            'Selecting a missing app offers the in-game installer')
      advance()
      check(get('.tour-install-progress')&&providers.length===doc.querySelectorAll('.tour-provider-picks button:disabled').length,
            'Installation displays progress and keeps the selected app')
      win.finishTourAgentInstallSample()
      check(get('[data-act=tutorialAction]').textContent.includes('Sign in to GitHub Copilot'),
            'An installed app can start sign-in')
      advance()
      check(get('.tour-agent-window').textContent.includes('offline preview'),'Sign-in uses an offline sample')
      keydown(doc.body,'Escape')
      check(step()==='agent_setup'&&get('[data-act=tutorialAction]').textContent.includes('Sign in'),
            'Leaving the sign-in window keeps the step locked')
      get('[data-act="chooseTourAgent:t3"]').click()
      check(get('[data-act=tutorialAction]').textContent.includes('Install T3 Code'),'T3 Code offers in-game installation')
      advance()
      win.finishTourAgentInstallSample()
      check(get('[data-act=tutorialAction]').textContent.includes('Open T3 Code'),'T3 Code opens its own app')
      advance()
      check(get('.tour-agent-window').textContent.includes('connection message'),'T3 Code waits for the agent’s connection')
      get('[data-act=confirmSampleAgent]').click()
      advance()
      check(doc.body.dataset.view==='tour_plugins','The connected T3 Code agent leads to plugin choices')
      get('[data-act=installPluginContinue]').click()
      check(doc.body.dataset.view==='hud'&&get('.hud-key[data-go=selected_agent] img')&&
            get('.hud-key[data-go=browser]'),'The village HUD pins Browser and the selected T3 Code agent')
      bay.go('controls',true)
      get('#content [data-go=tutorial]').click()
      keydown(doc.body,'ArrowUp')
      check(completed(),'Arrow keys reach the practice pin')
      keydown(doc.body,'Enter')
      check(step()==='keys','Keyboard walking bypasses the mouse lesson')
      get('[data-act=passLesson]').click()
      for(const key of ['=','=','-','-'])keydown(doc.body,key)
      check(completed(),'The zoom lesson can be completed with the keyboard')
      get('[data-act=skipTutorial]').click()
      check(step()==='agent_setup','Skipping the tutorial still offers agent setup')
      get('[data-act=skipTourAgents]').click()
      get('[data-act=installPluginContinue]').click()
      check(doc.body.dataset.view==='hud' && !doc.body.hasAttribute('data-touring'),'Plugin setup returns to the village')
    }
    function hudOverflow() {
      const values = win.eval('values')
      const motion = {motion:values.motion,hudStyle:values.hudStyle}
      Object.assign(values,{topDirection:1,bottomDirection:1,iconSize:160,corner:1,motion:false,hudStyle:0})
      bay.go('hud_shortcuts',true)
      for (const id of ['style','connections','help','build','watch']) {
        input('[data-filter=hud]',id)
        get('[data-act="addHud:bottom:'+id+'"]').click()
      }
      input('[data-filter=hud]','islands')
      get('[data-act="addHud:bottom:islands"]').click()
      input('[data-filter=hud]','Now playing')
      get('[data-act="addHud:bottom:media"]').click()
      for (const [width,height] of [[1920,1080],[1000,654]]) {
        frame.width = width
        frame.height = height
        frame.getBoundingClientRect()
        for (const dark of [false,true]) {
          bay.go('hud',true)
          appearance(dark)
          const top = get('.hud-corner.top'), settings = get('#resume')
          check(top.offsetLeft+top.offsetWidth===settings.offsetLeft+settings.offsetWidth &&
                top.offsetTop>=settings.offsetTop+settings.offsetHeight, 'Top HUD follows the outer edge below Settings')
          const rail = get('.hud-corner.bottom'), more = get('.hud-corner.bottom [data-more-hud]')
          check(!more.hidden && win.getComputedStyle(rail).overflow==='visible' &&
                rail.offsetTop>=0 && rail.offsetTop+rail.offsetHeight<=height, 'The rail fits without a scrollbar')
          more.click()
          const panel = get('.hud-overflow[open]')
          const tiles = [...panel.querySelectorAll('[data-go]')]
          check(panel.offsetLeft>=0 && panel.offsetLeft+panel.offsetWidth<=width && panel.offsetTop>=0 &&
                panel.offsetTop+panel.offsetHeight<=height && tiles.length===rail.querySelectorAll('[data-go]').length &&
                tiles.every(tile=>!tile.textContent.trim()&&tile.getAttribute('aria-label'))&&tiles[0].offsetTop===tiles[1].offsetTop,
                'More opens the entire corner in a bounded icon grid with named controls')
          const railTile = rail.querySelector(`[data-go="${tiles[0].dataset.go}"]`)
          const tileStyle = win.getComputedStyle(tiles[0]), railStyle = win.getComputedStyle(railTile)
          check(tileStyle.width===railStyle.width && tileStyle.borderTopLeftRadius===railStyle.borderTopLeftRadius &&
                tileStyle.borderTopWidth===railStyle.borderTopWidth && ['islands','media'].every(id=>panel.querySelector(`[data-go="${id}"][data-control-symbol]`)) &&
                parseFloat(win.getComputedStyle(panel).paddingLeft)>parseFloat(win.getComputedStyle(panel.querySelector('.hud-overflow-grid')).gap),
                'The grid shares rail tiles, uses compact symbols and has room around the icons')
          check(tiles[0]===doc.activeElement,'More focuses the first shortcut')
          const opening = panel.getAnimations()
          check(opening.some(animation=>animation.transitionProperty==='opacity'),'More fades in')
          for(const animation of opening)animation.finish()
          panel.getBoundingClientRect()
          keydown(doc.activeElement,'Escape')
          check(!panel.open && panel.isConnected && panel.getAnimations().some(animation=>animation.transitionProperty==='opacity') &&
                more===doc.activeElement,'Escape restores focus while the grid fades out')
          more.click()
          get('.hud-overflow[open] [data-go=style]').click()
          check(bay.currentView()==='style' && !doc.querySelector('.hud-overflow[open]'),'More uses the game shortcut routes')
        }
      }
      values.motion = true
      bay.go('hud',true)
      get('.hud-corner.bottom [data-more-hud]').click()
      const panel = get('.hud-overflow[open]')
      check(!panel.getAnimations().length,'Reduce motion opens the icon grid instantly')
      keydown(doc.activeElement,'Escape')
      check(!panel.isConnected,'Reduce motion closes the icon grid instantly')
      Object.assign(values,motion)
      appearance(false)
      bay.go('hud_shortcuts',true)
      get('[data-act=restoreHud]').click()
      bay.go('hud',true)
      check(get('.hud-corner.bottom [data-more-hud]').hidden,'A fitting rail omits More')
    }
    function breakwaterPackage() {
      const theme = win.eval('interfaceThemes.breakwater')
      const enable = '#content [data-key=breakwaterPlugin]'
      const style = key => win.getComputedStyle(doc.body).getPropertyValue(key).trim()
      bay.go('plugins', true)
      appearance(false)
      const stock = [style('--paper'), style('font-family')]
      get('[data-act=chooseSampleZip]').click()
      get('dialog[open] [data-act="installSamplePlugin:breakwater_settings"]').click()
      get('#content [data-go=breakwater_settings]').click()
      check(get(enable).getAttribute('aria-checked') === 'false', 'Breakwater installs disabled')
      get(enable).click()
      check(doc.body.dataset.interfaceTheme === 'breakwater' && style('font-family') !== stock[1],
            'Enabling the package applies Breakwater’s interface font')
      for (const [width,height,dark] of [[1920,1080,false],[1000,654,true],[390,844,true]]) {
        frame.width = width
        frame.height = height
        frame.getBoundingClientRect()
        bay.go('environment', true)
        appearance(dark)
        check(style('--paper') === theme.colors[dark ? 'dark' : 'light'].paper, 'Breakwater uses the package palette')
        check(style('--part-button-hover-border') === theme.colors[dark ? 'dark' : 'light'].button_focus &&
              style('--part-field-border-width') === '1px', 'Breakwater previews component recipes from its manifest')
        check(get('[data-key=time]>.sym>.interface-ink').getClientRects().length > 0
              && !doc.querySelector('[data-key=weather]>svg.art'), 'Breakwater uses its own Environment symbols')
        const rail = get('.rail'), first = get('.rail button')
        const shown = rail.getClientRects().length > 0
        check(shown === (width !== 390), 'Breakwater uses a labeled rail when space permits')
        check(first.textContent.trim() === 'Appearance', 'Breakwater orders the Settings rail from its recipe')
        if (shown) {
          first.focus()
          keydown(first, 'ArrowDown')
          check(doc.activeElement === get('.rail .rail-slot:nth-child(2) button'), 'Arrow keys move between Breakwater categories')
        }
        get('#heading').click()
        check(get('#option-list [role=option]').textContent.trim() === 'Appearance', 'The category picker uses the same order')
        keydown(doc.activeElement, 'Escape')
      }
      appearance(false)
      bay.go('breakwater_settings')
      get(enable).click()
      check(!doc.body.dataset.interfaceTheme && get(enable).getAttribute('aria-checked') === 'false' &&
            style('--paper') === stock[0] && style('font-family') === stock[1], 'Disabling Breakwater restores stock paint and fonts')
      get('[data-act=askSamplePluginRemoval]').click()
      get('[data-act=removeSamplePlugin]').click()
      bay.go('plugins', true)
      check(!doc.querySelector('#content [data-go=breakwater_settings]'), 'Removing Breakwater clears its installed entry')
    }
    function neutralUiPackage() {
      const style = (node,key) => win.getComputedStyle(node).getPropertyValue(key).trim()
      const enable = '#content [data-key=neutralUiPlugin]'
      bay.go('plugins',true)
      get('[data-act=chooseSampleZip]').click()
      get('dialog[open] [data-act="installSamplePlugin:neutral_ui_settings"]').click()
      get('#content [data-go=neutral_ui_settings]').click()
      check(!doc.body.dataset.interfaceTheme && get(enable).getAttribute('aria-checked') === 'false', 'Neutral UI installs disabled')
      get(enable).click()
      const variants = [ 'environment','appearance','graphics','audio','desktop_hud','controls','connectivity','integrations','agents','system' ]
      for (const [width,height] of [[1920,1080],[1000,654],[390,844]]) {
        frame.width = width
        frame.height = height
        frame.getBoundingClientRect()
        for (const dark of [false,true]) {
          appearance(dark)
          for (const route of [...variants,'build','bag','plugins','launcher']) {
            bay.go(route,true)
            const book = get('#book')
            const bounds = book.getBoundingClientRect()
            check(doc.body.dataset.interfaceTheme === 'neutral-theme' && style(doc.body,'font-family').includes('NeutralTheme'),
                  `Neutral UI applies Geist to ${route}`)
            if (bounds.width) check(bounds.left >= -1 && bounds.right <= width + 1, `Neutral UI fits ${route} at ${width}`)
          }
          bay.go('environment',true)
          check(style(doc.body,'--paper') === (dark?'#0a0a0a':'#ffffff'), 'Neutral UI uses shadcn Neutral backgrounds')
          check(style(doc.body,'--part-button-focus-border-width') === '3px' && style(doc.body,'--part-field-radius') === '8px',
                'Neutral UI uses the manifest focus ring and derived control radius')
          check(get('[data-key=time] [data-ink-theme=neutral-theme]').getClientRects().length > 0, 'The active theme supplies the Environment icon')
          get('#heading').click()
          check(doc.querySelectorAll('#option-list [role=option]').length === variants.length, 'The picker contains all Settings destinations')
          keydown(doc.activeElement,'Escape')
        }
      }
      bay.go('neutral_ui_settings',true)
      get(enable).click()
      check(!doc.body.dataset.interfaceTheme,'Disabling Neutral UI restores stock presentation')
      get('[data-act=askSamplePluginRemoval]').click()
      get('[data-act=removeSamplePlugin]').click()
      bay.go('guide-plugins',true)
      get('[data-act="previewInterface:neutral-theme"]').click()
      check(doc.body.dataset.interfaceTheme === 'neutral-theme','The guide can apply Neutral UI directly')
      get('[data-act="previewInterface:neutral-theme"]').click()
      check(!doc.body.dataset.interfaceTheme,'The guide can return to stock presentation')
    }
    function gnomeUiPackage() {
      const preview = '[data-act="previewInterface:gnome-theme"]'
      bay.go('guide-gnome-ui',true)
      check(get(preview).getAttribute('aria-pressed') === 'false', 'The GNOME UI chapter opens directly')
      get(preview).click()
      bay.go('plugins',true)
      const badge = get('[data-go=gnome_ui_settings] img.badge')
      check(offlineAsset(badge.src) && badge.getAttribute('src').includes('/gnome-theme/icon.png'),
            'The installed GNOME UI row uses the package icon')
      for (const [width,height] of [[1920,1080],[1000,654],[390,844]]) {
        frame.width = width
        frame.height = height
        frame.getBoundingClientRect()
        for (const dark of [false,true]) {
          appearance(dark)
          bay.go('graphics',true)
          const body = win.getComputedStyle(doc.body)
          const toggle = get('#content .switch')
          const glyph = get('.head [data-ink-theme=gnome-theme]')
          check(body.fontFamily.includes('GnomeThemeBody') &&
                body.getPropertyValue('--paper').trim() === (dark?'#222226':'#fafafb'), 'GNOME UI uses Adwaita Sans and the Adwaita window palette')
          check(win.getComputedStyle(glyph).stroke === 'none' &&
                win.getComputedStyle(toggle).fontSize === '0px' && toggle.getAttribute('aria-label'),
                'The preview draws filled Adwaita paths and hides only the visible switch label')
          check(win.getComputedStyle(toggle).width === '46px' &&
                win.getComputedStyle(toggle,'::before').width === '20px', 'The compact switch uses its recipe geometry')
          const book = get('#book')
          const rail = get('.rail')
          const card = get('.preferences-list')
          const quality = get('[data-pick=quality]')
          check(card.contains(quality) && card.contains(get('[data-do=fps]')), 'Rendering preferences share a boxed list')
          check(win.getComputedStyle(card).boxShadow !== 'none', 'Preferences use the theme card shadow')
          if (book.hasAttribute('data-leading-rail')) {
            const sidebar = rail.getBoundingClientRect()
            const sheet = get('.sheet').getBoundingClientRect()
            check(Math.abs(sidebar.top-sheet.top)<3 && Math.abs(sidebar.bottom-sheet.bottom)<3 && get('#heading').hidden,
                  'The sidebar covers the window height beside the page header')
            const starts = [...rail.querySelectorAll('.settings-sidebar-divider:not([hidden])')]
            check(starts.map(rule=>rule.nextElementSibling.querySelector('button').getAttribute('aria-label')).join(',')
                  === 'Display & graphics,Environment,System' && get('.settings-sidebar-items button').getAttribute('aria-label')==='Connectivity',
                  'The sidebar groups categories in the GNOME Settings order')
            get('#settings-menu').click()
            check(doc.querySelectorAll('#option-list [role=menuitem]').length===3, 'The Settings menu shows its three actions')
            get('#option-list [role=menuitem]:last-child').click()
            check(get('#modalTitle').textContent==='About Puffin Bay', 'The About action opens the game version dialog')
            keydown(doc.activeElement,'Escape')
            get('#settings-find').click()
            const input = get('#settings-filter input')
            input.value = 'audio'
            input.dispatchEvent(new win.Event('input',{bubbles:true}))
            check(rail.querySelectorAll('.rail-slot:not([hidden])').length===1 && starts.every(rule=>rule.hidden),
                  'Sidebar search hides dividers for empty sections')
            get('#settings-filter').dispatchEvent(new win.Event('submit',{bubbles:true,cancelable:true}))
            check(get('#preferences-title').textContent==='Audio' && get('#settings-filter').hidden,
                  'Submitting the sidebar search navigates and clears it')
          } else {
            get('#heading').click()
            const options = [...doc.querySelectorAll('#option-list [role=option]')]
            check(options.length === Object.keys(win.eval('nativeTabs')).length && options[0].textContent.trim()==='Connectivity',
                  'The category picker retains the full ordered Settings directory')
            keydown(doc.activeElement,'Escape')
          }
        }
      }
      bay.go('gnome_ui_settings',true)
      check(get('.plugin-title img.badge').getBoundingClientRect().width > 0,
            'The compact plugin details show the same badge')
      get('#content [data-key=gnomeUiPlugin]').click()
      check(!doc.body.dataset.interfaceTheme && !doc.body.dataset.toggleLabels, 'Disabling GNOME UI restores stock switches')
      get('[data-act=askSamplePluginRemoval]').click()
      get('[data-act=removeSamplePlugin]').click()
    }
    const tabs = new Map(Object.entries(win.eval('nativeTabs')))
    const guideRoutes = new Set([...win.eval('chapterIds'), 'kitchen', 'motion-states'])
    const aliases = win.eval('routeAliases')
    const linkedRoutes = new Set([...bay.ids, ...guideRoutes, ...Object.keys(aliases)])
    function windowAppearance(width) {
      const book = get('#book').getBoundingClientRect()
      const example = get('.window-example')
      const preview = example.getBoundingClientRect()
      const active = get('.live-window.focused')
      const inactive = get('.live-window:not(.focused)')
      const frameStyle = win.getComputedStyle(active)
      const accent = doc.createElement('span').style
      accent.color = win.getComputedStyle(example).getPropertyValue('--active').trim()
      check(example.style.getPropertyValue('--border') === '4px' && frameStyle.borderTopColor === accent.color &&
            example.style.getPropertyValue('--radius') === '12px' && frameStyle.boxShadow === 'none',
            'Stock app windows use a rounded 4 px accent frame with shadows off')
      check(win.getComputedStyle(inactive).borderTopColor !== accent.color,'The active preview window has the full accent')
      inactive.dispatchEvent(new win.PointerEvent('pointerdown',{bubbles:true,button:0}))
      check(inactive.classList.contains('focused') && win.getComputedStyle(inactive).borderTopColor === accent.color &&
            win.getComputedStyle(active).borderTopColor !== accent.color, 'Window borders follow focus')
      check(get('#trail .parent-label').textContent === 'System' &&
            get('#stock-results h3').textContent === 'Frame', 'Window appearance opens the game’s field group')
      if (width === 390) {
        check(example.classList.contains('inline'), 'Phone-width Window appearance keeps the preview inside the book')
        return
      }
      check(Math.abs(book.top-preview.top)<1 && Math.abs(book.width-preview.width)<1 && preview.left>book.right &&
            preview.right<=width+1, 'Window appearance fits the live preview beside its settings')
      const map = get('.live-window[data-pane=map]').getBoundingClientRect()
      const camera = get('.live-window[data-pane=camera]').getBoundingClientRect()
      const arranged = width === 1000 ? Math.abs(map.left-camera.left)<1 && camera.top>=map.bottom-1 :
                                       Math.abs(map.top-camera.top)<1 && camera.left>=map.right-1
      check(arranged, 'Dwindle fits the island map and camera at '+width+' physical pixels')
    }
    function visitRoutes(width, height, dark) {
      bay.go('hud', true)
      appearance(dark)
      for (const id of bay.ids) {
        bay.go(id, true)
        const note = id+' at '+width+' × '+height+' in '+(dark ? 'dark' : 'light')
        const mode = tabs.has(id) ? 'settings' : guideRoutes.has(id) ? 'guide' : id
        const confirmation = id === 'confirm_quit'
        const panel = get(confirmation ? 'dialog[open]' : doc.body.classList.contains('closed') ? '#world-hud' : '#content')
        check(confirmation || doc.body.dataset.view === mode, 'Wrong destination '+note)
        if (id === 'window_appearance_stock') windowAppearance(width)
        if (tabs.has(id)) check(get('#heading').textContent.trim() === tabs.get(id)[0], 'Wrong settings category '+note)
        check([...panel.querySelectorAll('button,input,h1,h2,h3,p:not(:empty),img[alt],.device-print-preview')]
              .some(el => el.getClientRects().length), 'Empty screen '+note)
        if (panel.id === 'content') check(panel.scrollWidth <= panel.clientWidth+1, 'Horizontal overflow '+note)
        for (const control of doc.querySelectorAll('#book,#resume,.hud-home,.hud-corner,.camera-head,.app-dock')) {
          const box = control.getBoundingClientRect()
          check(!box.width || (box.top >= -1 && box.left >= -1 && box.right <= width+1 && box.bottom <= height+1),
                (control.id || control.className)+' outside viewport in '+note)
        }
        for (const link of panel.querySelectorAll('[data-go]')) {
          check(linkedRoutes.has(link.dataset.go), 'Broken link from '+note+' to '+link.dataset.go)
        }
      }
    }
    function settingsNavigation(width) {
      bay.go('environment', true)
      const heading = get('#heading'), audio = tabs.get('audio')[0]
      const buttons = [...doc.querySelectorAll('.rail [data-nav]')]
      const labels = [...tabs.values()].map(([label]) => label)
      check(buttons.map(button => button.getAttribute('aria-label')).join() === labels.join(),
            'Settings rail lists the game categories in order')
      if (width === 390) check(!buttons[0].getClientRects().length, 'Compact Settings hides the side rail')
      if (width === 1920) {
        check(buttons[0].getClientRects().length, 'Wide Settings shows the side rail')
        buttons[labels.indexOf(audio)].click()
        check(heading.textContent.trim() === audio, 'The Settings rail switches categories')
        get('.rail [data-nav="0"]').click()
      }
      heading.click()
      const picker = get('#option-list:popover-open')
      const options = [...picker.querySelectorAll('[role=option]')]
      const pickerStyle = win.getComputedStyle(picker)
      check(pickerStyle.scrollbarWidth === 'none' && pickerStyle.overflowY === 'auto',
            'The category picker scrolls without a visible scrollbar')
      check(options.map(option => option.textContent.trim()).join() === labels.join(),
            'Settings picker lists the same categories as the rail')
      check(doc.activeElement === options[0] && options[0].getAttribute('aria-selected') === 'true',
            'The picker focuses the current category')
      for (let i = 0; i < labels.indexOf(audio); i++) keydown(doc.activeElement, 'ArrowDown')
      keydown(doc.activeElement, 'Enter')
      check(heading.textContent.trim() === audio && !picker.matches(':popover-open'),
            'Arrow keys and Enter select Audio')
      const sound = '#content [data-go=sound_detail]'
      get(sound).focus()
      get(sound).click()
      const trail = get('#trail')
      check(doc.body.dataset.view === 'sound_detail' && get('#trail .parent-label').textContent === audio &&
            trail.getBoundingClientRect().bottom <= heading.getBoundingClientRect().top,
            'The audio detail shows Back and its parent category above the title')
      get('#trail [data-act=back]').click()
      check(doc.body.dataset.view === 'settings' && heading.textContent.trim() === audio &&
            doc.activeElement !== get(sound), 'Pointer Back returns to Audio without focusing the opening row')
      get(sound).focus()
      get(sound).click()
      keydown(doc.activeElement, 'Escape')
      check(doc.body.dataset.view === 'settings' && heading.textContent.trim() === audio &&
            doc.activeElement === get(sound), 'Escape returns to Audio and focuses the opening row')
      bay.go('hud', true)
      bay.go('sound_detail', true)
      check(get('#trail .parent-label').textContent === audio, 'A direct audio detail uses its owning category')
      get('#trail [data-act=back]').click()
      check(doc.body.dataset.view === 'settings' && heading.textContent.trim() === audio,
            'Back returns a direct audio detail to Audio')
      bay.go('connectivity', true)
      get('#content [data-go=tailscale]').click()
      check(doc.body.dataset.view === 'tailscale', 'Connectivity opens Tailscale')
      bay.go('system', true)
      const language = () => get('[data-pick=language]')
      check(language().getAttribute('aria-label') === 'Language, Auto',
            'System defaults to Auto language, found ' + language().getAttribute('aria-label'))
      const selectLanguage = name => {
        language().click()
        Array.from(doc.querySelectorAll('#option-list [role=option]')).find(option=>option.textContent.trim()===name).click()
      }
      selectLanguage('Português (Brasil)')
      check(get('#modalTitle').textContent === 'Change language?' &&
            doc.activeElement === get('dialog[open] .actions .cancel'), 'Language reload requires confirmation')
      get('dialog[open] .actions .cancel').click()
      check(language().getAttribute('aria-label') === 'Language, Auto', 'Cancel keeps the original language')
      selectLanguage('简体中文')
      get('[data-act^="applyLanguage:"]').click()
      check(language().getAttribute('aria-label') === 'Language, 简体中文' && doc.activeElement === language(),
            'Applying the language returns focus to the System picker')
      selectLanguage('Auto')
      get('[data-act^="applyLanguage:"]').click()
      const quit = get('#content [data-do=quit]')
      quit.focus()
      quit.click()
      const stay = get('dialog[open] .actions .cancel')
      check(get('#modalTitle').textContent === 'Leave Puffin Bay?' && stay.textContent.trim() === 'Stay here' &&
            get('dialog[open] .actions').textContent.includes('Save and quit') && doc.activeElement === stay,
            'System opens the quit confirmation with Stay here focused')
      stay.click()
      check(!doc.querySelector('dialog[open]') && heading.textContent.trim() === tabs.get('system')[0] &&
            doc.activeElement === quit, 'Cancelling quit restores the System button')
      get('#content [data-go=backup]').click()
      check(heading.textContent.trim() === 'Settings backups', 'System opens the settings backup screen')
      get('[data-act=createBackup]').click()
      get('[data-act="restoreBackup:0"]').click()
      check(get('#modalTitle').textContent === 'Restore settings?' &&
            doc.activeElement === get('dialog[open] .actions .cancel'), 'Restore asks for confirmation and focuses Stay here')
      get('dialog[open] .actions .cancel').click()
      get('[data-act=importBackup]').click()
      check(get('#modalTitle').textContent === 'Import settings backup', 'Import opens the sample file picker')
      get('[data-act=chooseSettingsBackup]').click()
      check(get('#modalTitle').textContent === 'Restore settings?' &&
            get('dialog[open]').textContent.includes('Island settings.baysettings'), 'Import confirms the chosen settings copy')
      get('dialog[open] .actions .cancel').click()
      get('#trail [data-act=back]').click()
      check(heading.textContent.trim() === tabs.get('system')[0], 'Backing out of settings backups returns to System')
      bay.go('system_panel',true)
      get('[data-act="systemTab:2"]').click()
      get('[data-pick=lockProvider]').click()
      Array.from(doc.querySelectorAll('#option-list [role=option]')).find(option=>option.textContent.trim()==='Puffin Bay').click()
      check(get('[data-pick=lockProvider]').textContent.trim()==='Puffin Bay', 'Power selects the Puffin Bay locker')
      get('[data-act="previewSession:lock"]').click()
      check(offlineAsset(get('dialog[open] .native-lock-preview img').src) &&
            get('dialog[open] .native-lock-field').getAttribute('aria-label')==='Password field' &&
            !get('dialog[open] .native-lock-preview').textContent.trim() &&
            !doc.querySelector('dialog[open] input'), 'The offline lock preview shows only the illustration and blank password field')
      get('[data-act=closePuffinLockPreview]').click()
      bay.go('guide-hud',true)
      get('#content [data-do="trial_apps"]').click()
      check(get('#notice').textContent.includes('For the full version, run on Linux.'), 'Trial app action shows the Linux notice')
      bay.go('guide-navigation',true)
      get('[data-act=previewUpdateError]').click()
      check(get('.game-update [role=status]').textContent.includes('failed its SHA-256'), 'A checksum failure is visible in System')
      get('[data-act=checkGameUpdate]').click()
      check(get('.game-update [role=status]').textContent.includes('Checking GitHub'), 'System starts a commit check')
      win.tickGameUpdateSample()
      const local = get('[data-act="stageGameUpdate:client"]'), hosted = get('[data-act="stageGameUpdate:github"]')
      if (width < 1100) local.click()
      else hosted.click()
      check(get('.game-update [role=status]').textContent.includes('verifying'), 'Both choices verify the ZIP')
      win.tickGameUpdateSample()
      if (width < 1100) {
        check(get('.game-update [role=status]').textContent.includes('on this device'), 'The client option builds the game')
        win.tickGameUpdateSample()
      }
      check(get('.game-update [role=status]').textContent.includes('temporary island'), 'The candidate boots with a temporary island')
      win.tickGameUpdateSample()
      get('[data-act=restartGameUpdate]').click()
      check(get('#modalTitle').textContent === 'Restart Puffin Bay?', 'An update asks before restarting')
      keydown(doc.activeElement, 'Escape')
      check(!doc.querySelector('dialog[open]') && heading.textContent.trim() === tabs.get('system')[0],
            'Esc returns to the ready update')
    }
    function catalogNavigation() {
      bay.go('hud', true)
      keydown(doc.body, 'b')
      check(doc.body.dataset.view === 'builder', 'B opens build placement')
      bay.go('hud', true)
      get('.hud-corner.top [data-go=bag]').click()
      get('#content [data-go=build]').click()
      check(doc.body.dataset.view === 'build', 'Pockets opens the build catalog')
      get('[data-act="buildSection:Homes"]').click()
      const search = '[data-filter=buildCatalog]', room = '[data-build-piece=room]'
      input(search, 'Quick room')
      const results = [...doc.querySelectorAll('#content [data-build-piece]')].filter(tile => tile.getClientRects().length)
      check(results.length === 1 && results[0] === get(room), 'Catalog search finds Quick room in Homes')
      contextmenu(get(room))
      check(doc.body.dataset.view === 'build' && get(room).hasAttribute('data-pinned'),
            'Right-click pins the room without starting placement')
      get(search).focus()
      keydown(get(search), 'Enter')
      check(doc.body.dataset.view === 'builder', 'Enter starts placement of the first matching piece')
      const pins = '[data-act="builderGroup:Pins"]', openCatalog = '[data-act=openBuildCatalog]'
      get(pins).click()
      check(get('#world-hud '+room).hasAttribute('data-pinned'), 'Catalog pins appear in the builder tray')
      get(openCatalog).click()
      check(doc.body.dataset.view === 'build', 'The tray opens the full catalog')
      keydown(doc.activeElement, 'Escape')
      check(doc.body.dataset.view === 'builder' && get(pins).getAttribute('aria-pressed') === 'true' &&
            get('#world-hud '+room).hasAttribute('data-pinned'), 'Escape restores the previous tray group and pins')
      bay.go('hud', true)
    }
    check(doc.body.dataset.view === 'hud', 'Expected the island on launch')
    const widgets = [...doc.querySelectorAll('.widget-face')]
    check(widgets.length && widgets.every(el => el.offsetWidth === widgets[0].offsetWidth), 'Widget widths disagree')
    const sizes = [[1920,1080], [1000,654], [390,844]]
    const appearances = [true,false]
    for (const [width,height] of sizes) {
      frame.width = width
      frame.height = height
      frame.getBoundingClientRect()
      check(win.innerWidth === width && win.innerHeight === height, 'Viewport did not update')
      bay.go('hud', true)
      const monitor = get('.w-watch .widget-face'), clock = get('.w-environment .widget-face')
      check(!monitor.querySelector('[data-clock],[data-dayline]'), 'Watch displays system readings only')
      const metrics = [...monitor.querySelectorAll('[data-metric]')]
      check(metrics.map(el => el.dataset.metric).join() === 'cpu,gpu,ram' &&
            metrics.map(el => el.querySelector('small').textContent).join() === 'CPU,GPU,MEMORY' &&
            metrics.every(el => el.querySelector('.sym') && el.querySelector('b') &&
                                el.querySelector('.watch-meter').getBoundingClientRect().width > 0),
            'The stock monitor has three labeled hardware rows with usage bars at '+width)
      check(['CPU usage','GPU usage','RAM usage'].every(label => monitor.dataset.tooltip?.includes(label)),
            'The Watch widget tooltip describes all displayed readings')
      check(monitor.querySelector('.watch-capacity').textContent === '23 / 192 GiB',
            'The memory row includes used and total capacity at '+width)
      const gauge = monitor.querySelector('.system-rings')
      const divider = monitor.querySelector('.watch-divider')
      const narrow = monitor.closest('.w-watch').hasAttribute('data-narrow')
      check((gauge.getBoundingClientRect().width > 0) === !narrow &&
            (divider.getBoundingClientRect().width > 0) === !narrow,
            'The gauge and divider adapt together at '+width)
      check(clock.querySelector('[data-clock]').textContent && clock.querySelector('[data-dayline]').offsetHeight,
            'The clock shows the date and time at '+width)
      if (width === 1920) {
        const fill = monitor.querySelector('[data-metric=cpu] .watch-meter > span')
        const arc = monitor.querySelector('[data-watch-ring=cpu]')
        const level = el => parseFloat(win.getComputedStyle(el).strokeDasharray)
        const before = level(arc)
        const beforeWidth = fill.getBoundingClientRect().width
        win.tickWatchSample()
        const goal = parseFloat(arc.getAttribute('stroke-dasharray'))
        const barTransition = fill.getAnimations()[0], ringTransition = arc.getAnimations()[0]
        if (win.matchMedia('(prefers-reduced-motion: reduce)').matches || doc.body.classList.contains('reduce')) {
          check(!barTransition && !ringTransition && level(arc) === goal, 'Reduced motion updates Watch meters instantly')
        } else {
          check(barTransition && ringTransition && goal > before, 'The same Watch reading starts the bar and ring transitions')
          for (const transition of [barTransition,ringTransition]) {
            transition.pause()
            transition.currentTime = transition.effect.getTiming().duration / 4
          }
          const fillWidth = fill.getBoundingClientRect().width
          check(fillWidth > beforeWidth && level(arc) > before && level(arc) < goal,
                'Watch meters render intermediate positions')
          doc.body.classList.add('reduce')
          check(level(arc) === goal && !fill.getAnimations().length, 'Reduced motion stops an active Watch transition')
          doc.body.classList.remove('reduce')
        }
      }
      const toggle = get('.widget-collapse'), restore = get('.widget-restore')
      const column = get('.widget-column'), stack = get('#hud-widget-stack'), edge = get('.widget-edge')
      const printer = get('.w-printer_camera')
      check(printer.querySelector('.printer-track').offsetWidth > 0 &&
            printer.querySelector('.printer-percent').textContent === '68%',
            'The printer keeps print progress visible at '+width)
      if (width === 1920) {
        keydown(edge,'Home')
        check(!printer.querySelector('.u1-art').getBoundingClientRect().width &&
              printer.querySelector('.printer-video').offsetWidth > 0 &&
              printer.querySelector('.printer-job').textContent === 'Toadstool cottage',
              'Minimum widget width keeps the current job and camera in reach')
        keydown(edge,'End')
        check(printer.querySelector('.u1-art').getBoundingClientRect().width > 0 &&
              printer.querySelector('.machine-extra').offsetWidth > 0 &&
              printer.querySelector('.printer-video').offsetWidth > 0,
              'Maximum widget width shows the printer artwork and job details')
        edge.dispatchEvent(new win.MouseEvent('dblclick',{bubbles:true}))
      }
      const expanded = column.getBoundingClientRect()
      const resizable = !!edge.offsetHeight
      toggle.focus()
      toggle.click()
      const collapsed = column.getBoundingClientRect()
      const shortcut = doc.querySelector('.hud-corner.bottom .hud-key')
      check(restore.getAttribute('aria-expanded') === 'false' && stack.inert && !edge.offsetHeight &&
            doc.activeElement === restore && collapsed.width === restore.getBoundingClientRect().width &&
            collapsed.left === expanded.left && collapsed.bottom === expanded.bottom &&
            (!shortcut || shortcut.getBoundingClientRect().width === collapsed.width),
            'Collapsing leaves a matching shortcut in the corner at '+width)
      restore.click()
      check(toggle.getAttribute('aria-expanded') === 'true' && doc.activeElement === toggle && !stack.inert && restore.inert &&
            column.getBoundingClientRect().width === expanded.width && clock.offsetHeight && !!edge.offsetHeight === resizable,
            'Restoring keeps width and focus at '+width)
      if (width === 1920) {
        keydown(printer.querySelector('.printer-video'),'Enter')
        check(doc.body.dataset.view === 'printer_camera' && get('.printer-camera-frame img').offsetWidth > 0,
              'The focused HUD camera button opens the printer camera')
      }
      for (const dark of appearances) {
        visitRoutes(width, height, dark)
        settingsNavigation(width)
        bay.go('build', true)
        const sharedGroup = 'shared.harbor-workshop'
        get('[data-act="buildSection:'+sharedGroup+'"]').click()
        input('[data-filter=buildCatalog]', 'Puffin')
        const sharedTiles = [...doc.querySelectorAll('#content [data-build-piece]')].filter(tile=>!tile.hidden)
        check(sharedTiles.length===1 && sharedTiles[0].getAttribute('aria-label')==='Carved puffin',
              'Find a named piece in the Shared Objects collection at '+width)
        sharedTiles[0].click()
        check(get('[data-act="builderGroup:'+sharedGroup+'"]').getAttribute('aria-pressed')==='true' &&
              !doc.querySelector('.placement-panel .finish-swatches'),
              'Place the shared asset under its collection with its authored finish at '+width)
        bay.go('install_choice', true)
        const install = get('.install-panel')
        const bootBounds=install.getBoundingClientRect()
        const perch=get('.setup-puffin').getBoundingClientRect()
        check(perch.top >= 0 && Math.abs(perch.bottom-bootBounds.top)<4 && perch.left>bootBounds.left,
              'The puffin perches on the top rim of the setup frame')
        check(doc.activeElement === get('[data-install-mode=alongside]') && bootBounds.left >= 0 &&
              bootBounds.right <= width && bootBounds.bottom <= height, 'Linux setup fits and focuses Alongside at '+width)
        const firstMode=get('[data-install-mode=alongside]').getBoundingClientRect()
        const secondMode=get('[data-install-mode=dedicated]').getBoundingClientRect()
        check(width===390 ? secondMode.top>=firstMode.bottom : secondMode.left>=firstMode.right,
              'Linux setup cards stack at phone width and share a row on desktop')
        keydown(get('[data-install-mode=alongside]'),'ArrowRight')
        check(get('[data-install-mode=dedicated]').getAttribute('aria-pressed')==='true' &&
              doc.activeElement===get('[data-install-mode=dedicated]'), 'Arrow keys select a startup mode')
        get('[data-install-mode=alongside]').click()
        get('[data-act=installContinue]').click()
        check(doc.body.dataset.view==='tutorial','The temporary trial starts the tour')
        get('[data-act=skipTutorial]').click()
        get('[data-act=skipTourAgents]').click()
        const switchSelector='[data-act="installPluginToggle:watch"]'
        const setupList=get('.install-plugin-list')
        check(get('.install-panel h1').textContent==='Choose plugins' &&
              setupList.scrollHeight>setupList.clientHeight, 'Setup lists the available plugins in a scrollable panel')
        const setupBadges=[...setupList.querySelectorAll('.install-plugin-row > img[data-badge]')]
        check(setupBadges.length===setupList.querySelectorAll('.install-plugin-row').length,
              'Each setup plugin has an illustrated badge')
        const artColumn=parseFloat(doc.defaultView.getComputedStyle(setupBadges[0].parentElement).gridTemplateColumns)
        check(Math.abs(setupBadges[0].offsetWidth-artColumn)<1, 'The badge fills its art column at '+width)
        const watchArt=get('.install-plugin-row:has('+switchSelector+') img[data-badge=watch]').src
        check(get(switchSelector).getAttribute('aria-checked')==='true', 'The plugin starts with its stock default')
        get(switchSelector).focus()
        get(switchSelector).click()
        check(get(switchSelector).getAttribute('aria-checked')==='false' &&
              doc.activeElement===get(switchSelector), 'The plugin switch updates without moving focus')
        get('[data-act=installPluginContinue]').click()
        check(doc.body.dataset.view === 'hud', 'Confirmed plugin choices open the village')
        bay.go('desktop_setup', true)
        get('[data-install-mode=dedicated]').click()
        get('[data-act=installContinue]').click()
        check(doc.activeElement===get('[data-act=installBack]'), 'Dedicated setup focuses Back')
        keydown(get('[data-act=installBack]'),'Escape')
        check(doc.activeElement===get('[data-install-mode=dedicated]'), 'Escape returns to the selected desktop mode')
        get('[data-act=installContinue]').click()
        get('[data-act=installCopy]').click()
        check(get('.install-panel [role=status]').textContent.includes('Linux terminal') &&
              get('.install-panel [aria-label="Setup command"]').value.endsWith(' --mode dedicated'),
              'Copy setup command shows the command and terminal instructions')
        get('[data-act=installTerminal]').click()
        get('[data-act=installReady]').click()
        check(get('.install-panel h1').textContent === 'Ready for the next boot', 'Dedicated setup shows next-boot confirmation')
        get('[data-act=beginSampleTour]').click()
        check(doc.body.dataset.view === 'tutorial', 'Dedicated setup continues to the tutorial')
        bay.go('watch_settings', true)
        check(get('.plugin-title img[data-badge=watch]').src===watchArt,
              'Plugin details use the same badge as setup')
        check(get('[data-key=watchPlugin]').getAttribute('aria-checked')==='false', 'The island uses the confirmed plugin choice')
        bay.go('tour_plugins', true)
        get(switchSelector).click()
        get('[data-act=installPluginContinue]').click()
        bay.go('hud', true)
        contextmenu(get('.bay-hit[data-go=storage]'))
        const storage=get('[data-inventory-window] .sheet')
        const storageBounds=storage.getBoundingClientRect()
        check(doc.body.dataset.view==='storage' && get('.rail').hidden && get('#heading').textContent==='Travel chest' &&
              storageBounds.x>=0 && storageBounds.y>=0 && storageBounds.right<=width && storageBounds.bottom<=height,
              'Right-click opens standalone storage at '+width)
        check(get('[data-act="storageImport::trunk"]').textContent.includes('Import files'), 'Storage imports directly into the chest')
        const initialStore=get('[data-storage-pane=pockets] [data-act^="storageInsert:"]')
        const movedItem=initialStore.dataset.act.split(':')[1]
        initialStore.click()
        const reportTile='[data-storage-item="harbor-report"]'
        const fullName=get(reportTile).getAttribute('aria-label')
        for (const side of ['inside','pockets']) {
          const tile=get(`[data-storage-pane="${side}"] ${reportTile}`)
          const title=tile.querySelector('.storage-title'), move=tile.nextElementSibling
          const [start,end]=title.textContent.split('…')
          check(start && end && fullName.startsWith(start) && fullName.endsWith(end) && (width===390 || end.endsWith('013.md')) &&
                title.scrollWidth<=title.clientWidth && tile.dataset.tooltip.startsWith(fullName) &&
                tile.getBoundingClientRect().right<=move.getBoundingClientRect().left,
                'Long storage filenames fit beside their action at '+width+' in '+side)
          move.click()
        }
        check(get('[data-storage-item="tides"] .storage-title').textContent==='tides.ts', 'Short storage titles fit in full')
        get('[data-act="storageTake:tides"]').click()
        check(!doc.querySelector('[data-act="storageTake:tides"]'), 'Move to Pockets removes the file from storage')
        get('[data-act="storageInsert:tides"]').click()
        check(get('[data-act="storageTake:tides"]'), 'Store here returns the file to storage')
        get('[data-act="storageTake:'+movedItem+'"]').click()
        get('[data-act="item:trunk"]').click()
        const itemDetails=get('[data-item-details] .sheet')
        const itemBounds=itemDetails.getBoundingClientRect()
        check(doc.body.dataset.view==='item' && get('.rail').hidden && get('#heading').textContent==='Item details' &&
              itemDetails.textContent.includes('Travel chest') && itemBounds.x>=0 && itemBounds.y>=0 &&
              itemBounds.right<=width && itemBounds.bottom<=height,
              'Options opens chest details in a standalone window at '+width)
        const close=get('#close')
        check(doc.activeElement===close, 'The item window opens with Close focused')
        keydown(close,'Tab',true)
        check(doc.activeElement===get('#device-back'), 'Shift + Tab from Close reaches Back')
        keydown(doc.activeElement,'Tab',true)
        check(doc.activeElement===get('[data-act="place:trunk"]'), 'Shift + Tab wraps to the last item action')
        keydown(doc.activeElement,'Tab')
        check(doc.activeElement===get('#device-back'), 'Tab wraps to Back in item details')
        keydown(doc.activeElement,'Tab')
        check(doc.activeElement===close, 'Tab wraps to Close in item details')
        get('#device-back').click()
        check(doc.body.dataset.view==='storage','Back returns from Options to the chest')
        keydown(doc.activeElement,'Escape')
        check(doc.body.dataset.view==='hud','Escape closes the item window')
        bay.go('bag',true)
        check(get('[data-inventory-window] .sheet') && get('.rail').hidden &&
              get('[data-act=pocketImport]').textContent.includes('Import files'),'Pockets has its own window and import action')
        get('[data-act="bagTab:locker"]').click()
        check(get('#heading').textContent==='Locker','The Open Locker action opens the Locker')
        bay.go('hud',true)
        const floorFile='[data-inspect-item="floor_notes"]'
        get(floorFile).click()
        check(doc.body.dataset.view==='desktop' && get('#world-hud').textContent.includes('Island notes.md'),
              'Left-click opens the document in a managed window')
        get('[data-desktop-window="closed"]').click()
        bay.go('hud', true)
        contextmenu(get(floorFile))
        const fileDetails=get('[data-item-details] .sheet')
        const bounds=fileDetails.getBoundingClientRect()
        check(doc.body.dataset.view==='item' && get('.rail').hidden && get('#heading').textContent==='File details' &&
              bounds.x>=0 && bounds.y>=0 && bounds.right<=width && bounds.bottom<=height,
              'File details stay in an independent popup at '+width)
        check(fileDetails.textContent.includes('Document · 6 B') && !/(Read text|Version history)/.test(fileDetails.textContent),
              'File details show the type and size with the current file actions')
        for(const label of ['Pin to research board','Use on a website','Hold','Pocket']){
          const button=[...fileDetails.querySelectorAll('.chunk')].find(item=>item.textContent.trim()===label)
          check(button && parseFloat(win.getComputedStyle(button).borderTopWidth)>0,'Outlined file action '+label)
        }
        keydown(doc.activeElement,'Escape')
        check(doc.body.dataset.view==='hud','Escape closes the file popup')
        contextmenu(get(floorFile))
        get('[data-act="openDefaultFile:floor_notes"]').click()
        check(doc.body.dataset.view==='desktop' && get('.desktop-sample-window').getAttribute('aria-label')==='Island notes.md',
              'Open in default app opens the same document window')
        get('[data-desktop-window="closed"]').click()
      }
      for (const id of ['launcher','watch','window_settings','window_style','dock_settings','hud','desktop']) {
        bay.go(id, true)
        const hud = get('#world-hud'), panel = hud.hidden ? get('#content') : hud
        const note = id+' at '+width
        if (id === 'launcher') {
          const field = get('#launcher-query')
          const list=get('#launcher-results')
          check(field===doc.activeElement && list.children.length>7 && list.scrollHeight>list.clientHeight, 'Focused scrollable Launcher '+note)
          check([...get('.launcher-head').querySelectorAll('img')].every(image=>offlineAsset(image.src)), 'Offline launcher artwork '+note)
          check(win.getComputedStyle(field).outlineStyle==='none' &&
                win.getComputedStyle(field).borderColor!==win.getComputedStyle(field).backgroundColor,
                'One visible search border '+note)
          const row = list.querySelector('.launcher-result'), option = row.firstElementChild
          const bounds = row.getBoundingClientRect(), center = (bounds.top+bounds.bottom)/2
          check([...option.children].every(child=>{
            const rect = child.getBoundingClientRect()
            return Math.abs((rect.top+rect.bottom)/2-center)<1 && rect.top>bounds.top && rect.bottom<bounds.bottom
          }), 'The icon, text and tag share the padded result center '+note)
          check(win.getComputedStyle(get('#book .sheet')).borderColor===win.getComputedStyle(field).caretColor,
                'The Launcher frame and search use the same accent '+note)
        }
        if (id === 'watch') {
          check(!panel.querySelector('[data-clock],[data-dayline]') && panel.textContent.includes('GPU'),
                'The Watch detail shows metrics at '+width)
        }
        if (id === 'window_settings' || id === 'window_style') {
          const box = get('.window-example').getBoundingClientRect()
          const sheet = get('.sheet').getBoundingClientRect()
          check(box.left >= 0 && box.right <= width+1 && box.bottom <= height+1, 'Preview fits '+note)
          check(width >= 1000 ? box.left >= sheet.right : box.bottom <= panel.getBoundingClientRect().top+1,
                'Preview placement '+note)
          if (width >= 1000) {
            check(Math.abs(box.top-sheet.top)<1 && Math.abs(box.bottom-sheet.bottom)<1 &&
                  Math.abs(box.width-sheet.width)<1, 'Matching preview and settings frames '+note)
          }
          if (id === 'window_settings') {
            for (const [index,mode] of ['dwindle','tiled','floating','niri'].entries()) {
              get('[data-key=defaultLayout][data-val="'+index+'"]').click()
              check(get('.window-example').dataset.mode === mode, 'Preview '+mode)
            }
          } else {
            const pane=get('.live-window')
            check(pane && pane.querySelector('section[inert] .region-chart'), 'Current island in a read-only window '+note)
            check(!doc.querySelector('.live-window video'), 'No automatic window capture '+note)
            get('[data-choose-window]').click()
            get('[data-source=camera]').click()
            check(!doc.querySelector('.live-window .scene-live'), 'Hide a preview window '+note)
            get('[data-source=camera]').click()
            get('[data-dismiss-sources]').click()
            check(get('.live-window .scene-live'), 'Preview multiple windows '+note)
            const radius='[data-path="desktop.windows.corner_radius_px"]'
            const reset=radius+' [data-stock-reset]'
            check(get(reset).hidden, 'No restore icon at the default '+note)
            input(radius+' [data-stock-slider]','32')
            check(pane === get('.live-window'), 'Keep the same window when editing its frame '+note)
            check(get('.window-example').style.getPropertyValue('--radius') === '32px','Live corner radius')
            get('#stock-apply').click()
            check(!get(reset).hidden && get('#stock-apply').disabled, 'An applied override can be restored '+note)
            get(reset).click()
            check(get(reset).hidden && !get('#stock-apply').disabled &&
                  get('.window-example').style.getPropertyValue('--radius') === '12px', 'Restore hides the icon before Apply '+note)
            const gap='[data-path="desktop.layout.tile_gap_px"]'
            const field=gap+' [data-stock-input]', stockGap=get(field).value
            input(field,'25')
            check(get('.window-example').dataset.mode === 'spacing','Preview gap between windows')
            input(field,stockGap)
            check(get(gap+' [data-stock-reset]').hidden && get('#stock-clear').disabled, 'Typing the factory value hides the icon '+note)
            get('#stock-apply').click()
            check(get('#stock-apply').disabled, 'Apply saves the restored defaults '+note)
          }
        }
        if (id === 'dock_settings') {
          const lane=get('[data-dock-lane=shown]')
          get('[data-key=dockapptitles][data-val="1"]').click()
          check(!doc.querySelector('.dock-task .dock-label'),'Always hide removes app titles from the live dock preview')
          get('[data-key=dockapptitles][data-val="0"]').click()
          check(get('.dock-task .dock-label').textContent.trim(),'Always show restores app titles to the live dock preview')
          const hide=get('[data-act="hideDock:0"]')
          check(hud.inert && hud.querySelector('.app-dock.editor-preview') && !doc.querySelector('#content .app-dock'),
                'The dock preview stays at the screen edge '+note)
          const laneBox=lane.getBoundingClientRect(), card=lane.closest('.dock-editor-lane').getBoundingClientRect()
          check(hide.getBoundingClientRect().right <= laneBox.right+1 && laneBox.bottom <= card.bottom+1,
                'Dock row actions and scrolling fit inside their lane '+note)
          hide.click()
          check(get('[data-dock-lane=hidden] [data-act="showDock:projects"]'), 'Hide moves a control to Hidden '+note)
          get('[data-act=restoreDock]').click()
          check(get('[data-act="hideDock:0"]').getAttribute('aria-label') === 'Hide Workspaces' && get('[data-act=restoreDock]').disabled,
                'Reset restores the stock dock order '+note)
          get('[data-act="showDock:splitter"]').click()
          const splitter=get('[aria-label="Move Splitter earlier"]')
          check(doc.querySelectorAll('.dock-group').length===1,'A trailing splitter leaves no empty group')
          splitter.click()
          const groups=[...doc.querySelectorAll('.dock-group')]
          check(groups.length===2 && groups[0].getBoundingClientRect().right<groups[1].getBoundingClientRect().left &&
                groups[1].querySelector('.dock-island'),'A splitter starts a separate dock group')
          get('[data-act=restoreDock]').click()
        }
        if (id === 'hud' || id === 'desktop') {
          const dock = get('.app-dock').getBoundingClientRect()
          check(Math.abs(dock.left+dock.right-width)<2, 'Off-center dock '+note)
          if (id === 'desktop') {
            check(get('.app-dock').matches('.above.reserved'), 'The desktop starts with a top dock in Reserve space mode')
            const frame = win.getComputedStyle(get('.desktop-sample-window'))
            const accent = doc.createElement('span').style
            accent.color = frame.getPropertyValue('--active').trim()
            check(frame.borderTopWidth === '4px' && frame.borderTopColor === accent.color &&
                  frame.borderTopLeftRadius === '12px' && frame.boxShadow === 'none', 'The desktop uses the stock app frame '+note)
          }
          for (const neighbor of doc.querySelectorAll('.hud-home,.hud-corner.top,#resume:not([hidden]),.desktop-sample-window')) {
            const rect = neighbor.getBoundingClientRect()
            check(rect.left >= dock.right || rect.right <= dock.left || rect.top >= dock.bottom,
                  'Dock overlaps '+neighbor.className+' '+note)
          }
          get('[data-dock=window_settings]').click()
          const menu = get('#option-list:popover-open')
          for (const animation of menu.getAnimations()) animation.finish()
          const layout = menu.getBoundingClientRect()
          check(doc.querySelectorAll('#option-list button').length===4, 'Only four layout options')
          check(layout.top > dock.bottom && layout.bottom <= height, 'Layout menu bounds '+note)
          win.back()
        }
      }
    }
    catalogNavigation()
    bay.go('hud',true)
    const performancePanel=get('#desktop-performance')
    keydown(doc.body,'F9')
    check(!performancePanel.hidden && doc.body.dataset.view==='hud' &&
      performancePanel.textContent.includes('No app screens connected.'),'F9 opens Performance on the island')
    keydown(doc.body,'F9')
    check(performancePanel.hidden,'F9 hides Performance')
    function selectComputer(name) {
      win.eval('values.desk='+['Work','Home','Personal'].indexOf(name))
      bay.go(doc.body.dataset.view,true)
    }
    selectComputer('Home')
    check(get('.dock-task').dataset.dock === 'browser', 'Home computer tasks')
    selectComputer('Work')
    check(get('.dock-task').dataset.dock === 't3', 'Work computer tasks')
    const workspace = () => get('[data-dock=projects]')
    const chips = () => [...doc.querySelectorAll('.dock-workspaces [data-workspace]')].map(node=>Number(node.dataset.workspace))
    const workspaceChord=(number,shift=false)=>!doc.activeElement.dispatchEvent(new win.KeyboardEvent('keydown',{
      key:String(number%10),code:'Digit'+number%10,metaKey:true,shiftKey:shift,bubbles:true,cancelable:true
    }))
    check(chips().join()==='1'&&!doc.querySelector('#option-list:popover-open'),'The dock starts with a single inline workspace')
    check(workspaceChord(2) && chips().join()==='1' && doc.body.dataset.view==='desktop' &&
          !doc.querySelector('.workspace-chip[aria-current]'),'A number shortcut selects an empty workspace without adding a dock button')
    check(!doc.querySelector('[data-window-task]'),'Apps from workspace 1 are absent on an empty workspace')
    const desktopPerformance=()=>doc.activeElement.dispatchEvent(new win.KeyboardEvent('keydown',{
      key:'F9',metaKey:true,bubbles:true,cancelable:true
    }))
    desktopPerformance()
    check(!performancePanel.hidden && doc.body.dataset.view==='desktop' &&
          performancePanel.textContent.includes('Received 60/s'),'Super+F9 opens Performance over the desktop')
    desktopPerformance()
    check(performancePanel.hidden,'Super+F9 closes Performance without switching workspaces')
    get('[data-workspace="1"]').click()
    workspaceChord(2,true)
    check(chips().join()==='2' && get('[data-workspace="2"]').matches('[aria-current=true]'),
          'Moving the only app replaces its former workspace button')
    workspace().click()
    get('#option-list button').click()
    check(doc.activeElement===get('#workspace-name'),'Rename focuses the name field')
    input('#workspace-name','  Island Notes  ')
    get('#workspace-rename [type=submit]').click()
    check(get('[data-workspace="2"]').textContent==='Island Notes','The workspace chip shows the saved name')
    workspaceChord(5,true)
    check(chips().join()==='5' && get('[data-workspace="5"]').matches('[aria-current=true]') &&
          get('.dock-task').dataset.dock==='t3','Moving the only app creates only its numbered destination')
    workspaceChord(2)
    check(chips().join()==='5','An empty named workspace stays hidden after switching to it')
    bay.go('launcher',true)
    input('#launcher-query','calculator')
    keydown(get('#launcher-query'),'Enter')
    check(chips().join()==='2,5' && get('[data-workspace="2"]').textContent==='Island Notes',
          'Opening a window restores the saved name and preserves occupied workspace numbers')
    get('[data-desktop-window=closed]').click()
    check(chips().join()==='5','Closing the last app hides its workspace button')
    get('[data-workspace="5"]').click()
    check(get('[data-window-task]').dataset.dock==='t3'&&!doc.querySelector('.dock-window-workspace'),
          'Switching to an occupied workspace restores its dock apps without a workspace badge')
    workspaceChord(1,true)
    get('[data-desktop-window=maximized]').click()
    get('[data-dock=hud]').click()
    check(!doc.querySelector('.workspace-chip[aria-current]'),'Returning to the island clears the active workspace')
    get('[data-workspace="1"]').click()
    check(doc.body.dataset.view==='desktop' && get('.desktop-sample-window').matches('.maximized'),
          'Clicking the last workspace reopens the maximized app')
    get('[data-desktop-window=open]').click()
    for(const [width,height] of [[1920,1080],[1000,654]]){
      frame.width=width
      frame.height=height
      frame.getBoundingClientRect()
      for(const dark of [false,true]){
        appearance(dark)
        const bar=get('.app-dock').getBoundingClientRect()
        const strip=get('.dock-workspaces').getBoundingClientRect()
        const active=get('.dock-workspaces [aria-current=true]')
        const appearanceStyle=win.getComputedStyle(active)
        check(chips().join()==='1' && strip.height<=bar.height && strip.left>=bar.left && strip.right<=bar.right,
              'The workspace strip fits inline at '+width+' in '+(dark?'dark':'light')+' appearance')
        check(appearanceStyle.backgroundColor==='rgba(0, 0, 0, 0)' && appearanceStyle.boxShadow==='none' &&
              Number(appearanceStyle.fontWeight)>=800 &&
              strip.width===active.getBoundingClientRect().width,
              'Bold text marks the active workspace without a contour')
      }
    }
    bay.go('hud',true)
    check(!doc.querySelector('[data-dock=launcher]'),'An open app hides the Launcher button')
    selectComputer('Personal')
    check(!doc.querySelector('.dock-workspaces'),'A computer without apps has no workspace strip')
    get('[data-dock=launcher]').click()
    check(doc.body.dataset.view === 'launcher','The empty computer offers the Launcher button')
    bay.go('hud',true)
    selectComputer('Work')
    bay.go('launcher',true)
    const query = get('#launcher-query')
    const choose = key => query.dispatchEvent(new win.KeyboardEvent('keydown', {key, bubbles:true, cancelable:true}))
    check(doc.activeElement === query && get('#launcher-results [aria-selected=true]').textContent.includes('T3 Code'),
          'Launcher starts with a frequently used app and search focused')
    choose('ArrowDown')
    check(get('#launcher-results [aria-selected=true]').textContent.includes('Google Chrome'), 'Keyboard advances the selection')
    choose('PageDown')
    check(get('#launcher-results [aria-selected=true]').getAttribute('aria-posinset')==='8', 'Page through launcher results')
    input('#launcher-query', 'finder')
    check(get('#launcher-results [aria-selected=true]').textContent.includes('Files'), 'Search app aliases')
    get('.launcher-field button').click()
    check(!query.value && doc.activeElement===query, 'Clearing search returns focus to the field')
    input('#launcher-query', 'no such application')
    check(!doc.querySelector('#launcher-results [role=option]') && !query.hasAttribute('aria-activedescendant'),
          'No matches clears the active result')
    input('#launcher-query', 'all apps')
    choose('Enter')
    check(doc.body.dataset.view === 'app_library', 'Enter opens the matching launcher action')
    bay.go('hud',true)
    selectComputer('Personal')
    get('[data-dock=launcher]').click()
    input('#launcher-query','calculator')
    keydown(get('#launcher-query'),'Enter')
    check(!doc.querySelector('[data-dock=launcher]') && chips().join()==='1',
          'The first launched app creates the workspace strip and hides the Launcher button')
    get('[data-desktop-window=closed]').click()
    check(doc.querySelector('[data-dock=launcher]') && !doc.querySelector('.dock-workspaces'),
          'Closing the last app removes the workspace strip and restores the Launcher button')
    selectComputer('Work')
    for(const [width,height] of [sizes[0],sizes[2]]) {
      frame.width=width
      frame.height=height
      frame.getBoundingClientRect()
      for(const dark of [false,true]) {
        bay.go('app_library',true)
        doc.body.classList.toggle('dark',dark)
        const appQuery=get('#library-query'),list=get('#library-results')
        const appKey=key=>appQuery.dispatchEvent(new win.KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}))
        const grid=get('[data-library-view=grid]'),rows=get('[data-library-view=list]')
        grid.click()
        check(appQuery===doc.activeElement && list.dataset.layout==='grid', 'All apps starts with a searchable grid')
        const columns=Number(list.style.getPropertyValue('--app-columns'))
        check(width===1920?columns===4:columns===2, 'App grid reflows at '+width)
        input('#library-query','kicad pcb')
        check(list.querySelectorAll('[role=option]').length===2, 'Match all app search terms')
        rows.click()
        check(rows.getAttribute('aria-pressed')==='true' && list.dataset.layout==='list' && appQuery.value==='kicad pcb',
          'List keeps the active search')
        appKey('ArrowDown')
        check(get('#library-results [aria-selected=true]').textContent.includes('PCB Editor'), 'Down moves one list row')
        bay.go('hud',true)
        bay.go('app_library',true)
        check(get('[data-library-view=list]').getAttribute('aria-pressed')==='true','All apps remembers the chosen layout')
        input('#library-query','no such app')
        check(get('#library-results').textContent.includes('No matching apps') && get('#library-new').disabled,
          'Empty result feedback disables New window')
        check(get('#content').scrollWidth<=get('#content').clientWidth+1,'Launcher fits at '+width)
        input('#library-query','firefox')
        get('.library-app').dispatchEvent(new win.MouseEvent('contextmenu',{bubbles:true,cancelable:true}))
        check(doc.body.dataset.view==='app_key_shortcut' && doc.activeElement.id==='app-shortcut-letter',
          'Right-click opens the editor and focuses the letter')
        const editor=get('.app-key-editor').getBoundingClientRect()
        check(editor.left>=0&&editor.right<=width&&editor.top>=0&&editor.bottom<=height,
          'App key editor fits at '+width+(dark?' dark':' light'))
        const shortcut=width===1920?'J':'Super + Ctrl + Alt + Shift + W'
        const keycap=width===1920?'J':'⊞⌃⌥⇧W'
        input('#app-shortcut-letter',shortcut)
        get('[data-save-app-key]').click()
        check(get('#library-query').value==='firefox' && get('.library-app kbd').textContent===keycap,
          'Saving keeps the search and shows the shortcut')
        for(const layout of ['grid','list']){
          get('[data-library-view='+layout+']').click()
          const card=get('.library-app').getBoundingClientRect()
          const art=get('.library-app .badge').getBoundingClientRect()
          const cap=get('.library-app kbd').getBoundingClientRect()
          check(art.right<cap.left && cap.right<=card.right && cap.top>=card.top && cap.bottom<=card.bottom,
            'The shortcut fits beside the app icon in '+layout+' at '+width)
        }
        input('#library-query','google chrome')
        get('#library-query').dispatchEvent(new win.KeyboardEvent('keydown',{key:'F10',shiftKey:true,bubbles:true,cancelable:true}))
        input('#app-shortcut-letter',shortcut)
        check(get('[data-save-app-key]').textContent.includes('Replace shortcut') && get('#app-shortcut-status').textContent.includes('Firefox'),
          'A duplicate shortcut names the assigned app')
        get('[data-save-app-key]').click()
        check(get('.library-app kbd').textContent===keycap,'Replace moves the badge to Chrome')
        input('#library-query','firefox')
        check(!doc.querySelector('.library-app kbd'),'Firefox loses the replaced shortcut')
        input('#library-query','google chrome')
        get('.library-app').dispatchEvent(new win.MouseEvent('contextmenu',{bubbles:true,cancelable:true}))
        get('[data-remove-app-key]').click()
        check(!doc.querySelector('.library-app kbd'), 'Removing the shortcut clears its badge')
      }
    }
    bay.go('hud',true)
    win.eval("lists.top=lists.top.filter(id=>id!=='bag');lists.bottom.push('bag')")
    bay.go('hud',true)
    const pocketCap=()=>get('.hud-corner [data-go=bag] kbd')
    const capAppearance=cap=>{
      const style=win.getComputedStyle(cap)
      return [style.backgroundColor,style.color,style.borderColor,style.bottom,style.right].join()
    }
    const stockCap=capAppearance(pocketCap())
    contextmenu(get('.hud-corner [data-go=bag]'))
    input('[data-filter=hud]','calculator')
    get('[data-act="addHud:bottom:calculator"]').click()
    bay.go('hud',true)
    const calcPin='.hud-corner [data-go=calculator]'
    contextmenu(get(calcPin))
    input('#app-shortcut-letter','I')
    check(get('#app-shortcut-status').textContent.includes('Pockets'),'The HUD app identifies Pockets as the owner of I')
    keydown(get('#app-shortcut-letter'),'Enter')
    check(doc.body.dataset.view==='app_key_shortcut','Enter does not confirm a conflicting reassignment')
    get('[data-save-app-key]').click()
    check(get(calcPin+' .app-shortcut-badge').textContent==='I' && !doc.querySelector('.hud-corner [data-go=bag] kbd'),
      'Replacing I shows the Calculator badge and clears Pockets’s badge')
    check(capAppearance(get(calcPin+' .app-shortcut-badge'))===stockCap,'App and game HUD badges share paint and lower-right position')
    contextmenu(get(calcPin))
    get('[data-remove-app-key]').click()
    check(pocketCap().textContent==='I'&&!doc.querySelector(calcPin+' .app-shortcut-badge'),
      'Removing the app shortcut restores Pockets’ I badge')
    keydown(doc.body,'i')
    check(doc.body.dataset.view==='bag','I opens Pockets again after the app releases it')
    bay.go('hud',true)
    win.eval("lists.bottom=lists.bottom.filter(id=>id!=='bag');lists.top.unshift('bag')")
    bay.go('hud',true)
    contextmenu(get(calcPin))
    const record=get('[data-record-app-key]')
    record.click()
    record.dispatchEvent(new win.KeyboardEvent('keydown',{key:'z',ctrlKey:true,bubbles:true,cancelable:true}))
    check(get('#app-shortcut-letter').value==='Ctrl + Z' && get('#app-shortcut-status').textContent.includes('Undo item move'),
      'Recording a combination shows the stock action it would replace')
    get('[data-save-app-key]').click()
    check(get(calcPin+' .app-shortcut-badge').textContent==='⌃Z','The HUD shows a compact combination badge')
    doc.body.dispatchEvent(new win.KeyboardEvent('keydown',{key:'z',ctrlKey:true,bubbles:true,cancelable:true}))
    check(doc.body.dataset.view==='desktop' && get('[data-window-task][aria-current=true]').dataset.dock==='calculator',
      'The reassigned combination launches Calculator from the island')
    bay.go('hud',true)
    contextmenu(get(calcPin))
    get('[data-remove-app-key]').click()
    bay.go('keys',true)
    input('#keys-query','undo item move')
    check(get('[data-key-binding=undo]').textContent.includes('Ctrl'),'Removing the app modifier chord restores Undo')
    bay.go('hud',true)
    contextmenu(get(calcPin))
    get('[data-edit-app-hud]').click()
    get('[data-hud-selected=calculator] [aria-label="Remove Calculator"]').click()
    bay.go('keys',true)
    get('[data-keys-reset]').click()
    get('[data-confirm-reset]').click()
    bay.go('quick_find',true)
    check(doc.body.dataset.view==='launcher' && !bay.ids.includes('quick_find'),'The old route opens the same Launcher')
    input('#launcher-query','tide report')
    check(get('#launcher-results [aria-selected=true]').textContent.includes('Tide report.pdf'),'Search includes files')
    get('#launcher-query').dispatchEvent(new win.KeyboardEvent('keydown',{key:'Tab',bubbles:true,cancelable:true}))
    check(get('#launcher-filter').value==='Windows' && !doc.querySelector('#launcher-results [role=option]'),
          'Tab filters the same query to Windows')
    const openedChrome = []
    for (let i=0; i<3; i++) {
      bay.go('launcher',true)
      input('#launcher-query','google chrome')
      check(get('#launcher-open').textContent.includes('New window'),'Matching the app name offers a new window')
      get('#launcher-open').click()
      openedChrome.push(get('.desktop-sample-window').getAttribute('aria-label'))
    }
    check(new Set(openedChrome).size===3,'Repeated opens create distinct Chrome windows')
    bay.go('launcher',true)
    input('#launcher-query','google chrome')
    keydown(get('#launcher-query'),'Tab')
    const originalChrome = [...doc.querySelectorAll('#launcher-results [role=option]')]
      .find(option=>option.querySelector('b').textContent===openedChrome[0])
    check(originalChrome,'Windows includes the first Chrome instance')
    originalChrome.click()
    check(get('.desktop-sample-window').getAttribute('aria-label')===openedChrome[0],'Selecting a window brings that instance forward')
    const dockTitles=()=>[...doc.querySelectorAll('[data-window-task] .dock-label')].map(label=>label.textContent)
    const dockOrder=dockTitles()
    let dockIndex=dockOrder.indexOf(openedChrome[0])
    check(dockIndex>=0&&openedChrome.every(title=>dockOrder.includes(title)),'All Chrome instances have separate dock entries')
    for(const direction of [1,-1]){
      for(let i=0;i<dockOrder.length;i++){
        doc.body.dispatchEvent(new win.KeyboardEvent('keydown',{key:direction>0?'ArrowRight':'ArrowLeft',
          metaKey:true,bubbles:true,cancelable:true}))
        dockIndex=(dockIndex+direction+dockOrder.length)%dockOrder.length
        check(get('[data-window-task][aria-current=true] .dock-label').textContent===dockOrder[dockIndex] &&
              dockTitles().join()===dockOrder.join(),'The arrow shortcut cycles in stable dock order')
      }
    }
    for(const title of openedChrome){
      const button=[...doc.querySelectorAll('[data-window-task]')].find(task=>task.querySelector('.dock-label')?.textContent===title)
      if(!button.hasAttribute('aria-current'))button.click()
      get('[data-desktop-window="closed"]').click()
    }
    for(let i=0;i<6;i++){
      bay.go('launcher',true)
      input('#launcher-query','firefox')
      get('#launcher-open').click()
      get('[data-desktop-window="closed"]').click()
    }
    bay.go('launcher',true)
    check(get('#launcher-results [aria-selected=true]').textContent.includes('Firefox'),'The Launcher learns from repeated opens')
    input('#launcher-query','google chrome')
    check(get('#launcher-results [aria-selected=true]').textContent.includes('Google Chrome'),'An exact title stays first')
    bay.go('hud',true)
    bay.go('launcher')
    const chord=(key,mods)=>doc.activeElement.dispatchEvent(new win.KeyboardEvent('keydown',{key,...mods,bubbles:true,cancelable:true}))
    chord('k',{ctrlKey:true,altKey:true})
    check(doc.body.dataset.view!=='launcher','Ctrl+Alt+K dismisses the Launcher')
    chord(' ',{metaKey:true})
    check(doc.body.dataset.view==='launcher' && doc.activeElement.id==='launcher-query','Super+Space opens that same search')
    bay.go('launcher',true)
    get('.launcher-head [data-go=keys]').click()
    check(doc.body.dataset.view === 'keys', 'Launcher shortcut help')
    const keySearch = get('#keys-query'), launcherBinding = '[data-key-binding=launcher]'
    check(doc.activeElement === keySearch, 'Keyboard shortcuts opens with search focused')
    input('#keys-query', 'launcher')
    const originalBinding = get(launcherBinding).getAttribute('aria-label')
    check(keySearch.getAttribute('aria-activedescendant') === get(launcherBinding).id,
          'Shortcut search selects the matching action')
    keydown(keySearch, 'Enter')
    get('#key-recording[open] [data-unassign-binding]').click()
    check(get(launcherBinding).textContent.includes('Unassigned') && doc.activeElement === keySearch,
          'Unassign clears the binding and returns to search')
    keydown(keySearch, 'Enter')
    get('#key-recording[open] [data-default-binding]').click()
    check(get(launcherBinding).getAttribute('aria-label') === originalBinding, 'Default restores the stock shortcut')
    bay.go('desktop',true)
    const strip = get('.app-dock.overflow .dock-strip')
    check(strip.scrollWidth > strip.clientWidth, 'The compact dock scrolls to keep its window actions')
    const task = '[data-window-task]'
    check(get(task+' .dock-label').getBoundingClientRect().width>0,'Always show keeps app titles visible in an overflowing dock')
    const windowActions = () => [...get('#option-list:popover-open[aria-label="Window actions"]').querySelectorAll('[role=option]')]
    contextmenu(get(task))
    const actions = windowActions()
    check(actions.map(row => row.querySelector('span:not(.option-check)').textContent).join() === 'Maximize,Minimize,View on the island,Close app,App keyboard shortcut',
          'The task menu exposes the window actions')
    actions[4].click()
    check(doc.body.dataset.view==='app_key_shortcut','The dock can edit a running app’s shortcut')
    input('#app-shortcut-letter','J')
    get('[data-save-app-key]').click()
    check(!doc.querySelector(task+' kbd')&&get(task).getAttribute('aria-label').includes('J'),
      'The dock keeps the shortcut in the app label without drawing a badge')
    contextmenu(get(task))
    windowActions()[4].click()
    get('[data-remove-app-key]').click()
    contextmenu(get(task))
    windowActions()[1].click()
    check(get(task).hasAttribute('data-minimized'), 'The window task remains in the dock when minimized')
    contextmenu(get(task))
    const restore = windowActions()[0]
    check(restore.textContent.includes('Restore'), 'The minimized window has a Restore action')
    restore.click()
    check(!get(task).hasAttribute('data-minimized'), 'Restore reopens the selected window')
    get('[data-dock=hud]').click()
    check(get('[data-dock=hud]').getAttribute('aria-current') === 'location', 'Return to island')
    const locations=()=>get('#option-list:popover-open[aria-label="Choose location"]')
    check(!get('[data-dock=hud]').querySelector('.sym'),'The walking dock location badge uses its artwork and name')
    get('[data-dock=hud]').click()
    check([...locations().querySelectorAll('[role=option]')].map(el=>el.textContent.trim()).join()==='Island,Office,Moon' &&
          doc.activeElement===locations().firstElementChild && doc.activeElement.matches('[aria-selected=true]'),
          'Island comes first and is the default location')
    const placeArt = el => [el.querySelector('img.badge').src,win.getComputedStyle(el).backgroundColor]
    const islandArt = placeArt(locations().firstElementChild), officeArt = placeArt(locations().children[1])
    const moonArt = placeArt(locations().lastElementChild)
    check(islandArt.every((value,i)=>value!==officeArt[i] && value===placeArt(get('[data-dock=hud]'))[i]),
          'The Island dock and menu match, and Office has distinct artwork and paint')
    keydown(doc.activeElement,'ArrowDown')
    keydown(doc.activeElement,'Enter')
    check(get('[data-dock=hud] .dock-label').textContent==='Office','The dock shows the selected location')
    if(!win.eval('values.motion')){
      check(get('.location-flight').dataset.transport==='teleport','The avatar teleports from Island to Office')
      bay.go('islands',true)
      get('[data-act="chooseLocation:island"]').click()
      check(get('.location-flight').dataset.transport==='teleport' && doc.body.dataset.location==='island',
            'The avatar teleports back from Office to Island')
      bay.go('islands',true)
      get('[data-act="chooseLocation:office"]').click()
    }else check(!doc.querySelector('.location-flight'),'Reduced motion skips the teleport clip')
    check(officeArt.every((value,i)=>value===placeArt(get('[data-dock=hud]'))[i]),
          'Choosing Office carries its artwork and paint into the dock')
    check(doc.body.dataset.location==='office' && doc.body.dataset.floor==='1', 'The first visit starts at reception')
    get('[data-act="officeFloor:2"]').click()
    check(doc.body.dataset.floor==='2', 'The elevator changes floors')
    bay.go('islands',true)
    check(get('.office-directory .sink-tag').parentNode.textContent.includes('Studio') &&
          !doc.querySelector('.region-map'), 'Travel shows the current floor and office directory')
    get('[data-act=officeBuild]').click()
    check(doc.querySelectorAll('[data-build-piece^=office_]').length===16 &&
          !doc.querySelector('[data-act="buildSection:Garden"]'), 'Office opens its own Builder collection')
    get('[data-act="buildSection:Homes"]').click()
    check(get('[data-build-piece=room]') && !doc.querySelector('[data-build-piece=house],[data-build-piece=project_home]'),
          'Indoor room construction excludes houses')
    bay.go('desktop',true)
    const appLocation=get('[data-dock=hud]')
    check(!appLocation.querySelector('.sym')&&!doc.querySelector('[data-dock=location]'),
          'App view has a single location badge')
    contextmenu(appLocation)
    check(doc.body.dataset.view==='desktop' && doc.activeElement===locations().children[1],
          'Right-clicking the badge opens the picker in the desktop')
    keydown(doc.activeElement,'Escape')
    check(doc.activeElement===appLocation,'Escape returns focus to the location badge')
    keydown(appLocation,'F10',true)
    check(doc.activeElement===locations().children[1],'Shift + F10 opens the picker from the badge')
    keydown(doc.activeElement,'Escape')
    get('[data-dock=hud]').click()
    check(doc.body.dataset.view==='hud' && get('[data-dock=hud] .dock-label').textContent==='Office',
          'The desktop badge returns to the chosen location')
    bay.go('islands',true)
    get('[data-act="chooseLocation:moon"]').click()
    if(!win.eval('values.motion')){
      check(get('.location-flight').dataset.transport==='relay','Office to Moon uses the teleport pad')
      check(get('#scene .lunar-sky').loop,'The landing site plays the recorded comet passes')
      bay.go('islands',true)
      get('[data-act="chooseLocation:office"]').click()
      check(get('.location-flight').dataset.transport==='relay','Moon to Office uses the teleport pad')
      check(!doc.querySelector('.lunar-sky'),'Returning to the Office stops the sky animation')
      bay.go('islands',true)
      get('[data-act="chooseLocation:moon"]').click()
    }
    check(doc.body.dataset.location==='moon' && moonArt.every((value,i)=>value!==islandArt[i] &&
          value!==officeArt[i] && value===placeArt(get('[data-dock=hud]'))[i]), 'Moon has its own gray badge in both places')
    get('[data-act=moonEnter]').click()
    check(doc.body.dataset.lunar==='cabin', 'The airlock leads to the furnished cabin')
    get('[data-act=moonLanding]').click()
    bay.go('islands',true)
    get('[data-act=moonBuild]').click()
    check(doc.querySelectorAll('[data-build-piece^=moon_]').length===8,'Build with all eight lunar pieces')
    bay.go('office_settings',true)
    get('[data-key=officePlugin]').click()
    check(doc.body.dataset.location==='moon','Disabling Office keeps the lunar location')
    bay.go('moon_settings',true)
    get('[data-key=moonPlugin]').click()
    bay.go('hud',true)
    check(get('[data-dock=hud][aria-disabled=true] .dock-label').textContent==='Island' &&
          !doc.querySelector('[data-dock=hud][aria-haspopup]'),'Disabling both locations leaves only Island')
    bay.go('build',true)
    check(!doc.querySelector('[data-act="buildSection:Office"]') && get('[data-build-piece=house]'),
          'Returning to Island restores the island catalog')
    bay.go('moon_settings',true)
    get('[data-key=moonPlugin]').click()
    bay.go('office_settings',true)
    get('[data-key=officePlugin]').click()
    bay.go('plugins',true)
    get('[data-act=chooseSampleZip]').click()
    get('dialog[open] [data-act=installSamplePlugin]').click()
    get('#content [data-go=hello_settings]').click()
    const enablePackage = '#content [data-key=helloPlugin]'
    check(get(enablePackage).getAttribute('aria-checked') === 'false' &&
          !doc.querySelector('#content [data-go=plugin_content]'), 'An installed ZIP starts disabled')
    get(enablePackage).click()
    get('#content [data-go=plugin_content]').click()
    const runCommand = get('[data-act=runSamplePlugin]')
    const commandStyle = win.getComputedStyle(runCommand)
    const recipe = name => commandStyle.getPropertyValue('--'+name).trim()
    const paletteProbe = doc.createElement('span')
    paletteProbe.style.cssText = 'color:var(--pine-ink);background:var(--tint)'
    runCommand.append(paletteProbe)
    const paletteStyle = win.getComputedStyle(paletteProbe)
    check(commandStyle.minHeight === recipe('compact') && commandStyle.paddingLeft === recipe('compact-button-inset') &&
          commandStyle.borderTopLeftRadius === recipe('compact-button-corner') && commandStyle.fontSize === recipe('compact-button-size') &&
          commandStyle.backgroundColor === paletteStyle.backgroundColor && commandStyle.color === paletteStyle.color &&
          runCommand.getAttribute('aria-label') === 'Run Say hello', 'The host applies the compact Paint recipe to the ZIP command')
    paletteProbe.remove()
    runCommand.click()
    check(get('#notice').textContent.includes('Hello from the island'), 'The host runs the enabled sample add-on command')
    bay.go('watch_settings',true)
    get('[data-key=watchMetric_gpu_temperature]').click()
    bay.go('hud',true)
    check(get('.w-watch [data-metric=gpu_temperature]').textContent.includes('56 °C'),
          'Selecting GPU temperature shows the sensor on the preview HUD')
    bay.go('watch_settings',true)
    get('[data-key=watchMetric_gpu_temperature]').click()
    get('[data-key=watchPlugin]').click()
    bay.go('hud',true)
    check(!doc.querySelector('.w-watch') && get('.w-environment [data-clock]').textContent,
          'The clock stays visible when the Watch plugin is disabled')
    bay.go('watch_settings',true)
    get('[data-key=watchPlugin]').click()
    bay.go('config',true)
    get('#stock-next').click()
    check(get('#stock-results').dataset.page === '1', 'Next page')
    input('[data-filter=stock]', 'HUD spacing')
    const spacingInput=key=>'[data-path="ui.hud.'+key+'_px"] input'
    const spacing={top_shortcut_margin_right:60,top_shortcut_margin_top:21,top_shortcut_gap:7,
      widget_margin_left:14,widget_margin_bottom:51,widget_gap:8,
      bottom_shortcut_margin_right:41,bottom_shortcut_margin_bottom:13,bottom_shortcut_gap:4,
      quickbar_margin_bottom:27,quickbar_gap:23}
    input(spacingInput('top_shortcut_margin_right'),'-2')
    check(get(spacingInput('top_shortcut_margin_right')).getAttribute('aria-invalid')==='true','Reject negative HUD padding below automatic')
    for(const [key,value] of Object.entries(spacing))input(spacingInput(key),String(value))
    input('[data-path="desktop.dock.edge_margin_px"] input','32')
    input('[data-filter=stock]', 'desktop.dock.app_edge_margin_px')
    input('[data-path="desktop.dock.app_edge_margin_px"] input','12')
    frame.width=1920
    frame.height=1080
    frame.getBoundingClientRect()
    bay.go('hud',true)
    check(get('#resume').offsetTop!==21,'HUD ignores drafts')
    bay.go('config',true)
    get('#stock-apply').click()
    bay.go('hud',true)
    const settings=get('#resume'),top=get('.hud-corner.top')
    const apps=get('.hud-corner.bottom'),column=get('.hud-left'),bar=get('.inventory-row')
    const right=el=>el.offsetLeft+el.offsetWidth,bottom=el=>el.offsetTop+el.offsetHeight
    const gap=el=>parseFloat(win.getComputedStyle(el).gap)
    check(right(settings)===1860 && top.offsetTop===21 && settings.offsetTop===21 &&
          settings.offsetLeft-right(top)===7 && gap(top)===7,'Top shortcuts include the gap to Settings')
    check(column.offsetLeft===14 && bottom(column)===1029 && gap(get('.widget-stack'))===8,'Widget insets and gap')
    check(right(apps)===1879 && bottom(apps)===1067 && gap(apps)===4,'App shortcut insets and gap')
    check(bottom(bar)===1053 && gap(bar)===23 && get('.app-dock').offsetTop===32,'Pocket and dock spacing')
    bay.go('desktop',true)
    check(get('.app-dock').offsetTop===12,'The app-view dock uses its separate stock inset')
    bay.go('config',true)
    get('#stock-clear').click()
    get('#stock-apply').click()
    frame.width=390
    frame.height=844
    frame.getBoundingClientRect()
    input('[data-filter=stock]', 'preferences.hud_widgets.hidden')
    get('[data-stock-add]').click()
    input('[data-stock-input]', 'watch')
    check(!get('#stock-apply').disabled, 'Array did not stage a change')
    get('#stock-apply').click()
    check(get('#stock-apply').disabled, 'Apply did not clear pending changes')
    get('#stock-clear').click()
    check(!doc.querySelector('[data-stock-input]'), 'Reset did not restore empty array')
    input('[data-filter=stock]', 'world.ocean.shallow_water')
    check(doc.querySelectorAll('.stock-rgb input').length === 3, 'Linear RGB editor')
    const chip = '.stock-color .stock-swatch'
    const value = '.stock-color [data-stock-input]'
    input('[data-filter=stock]', 'desktop.windows.border_color')
    const original = get(value).value
    for (const [width,height] of sizes) {
      frame.width = width
      frame.height = height
      frame.getBoundingClientRect()
      win.dispatchEvent(new win.Event('resize'))
      const trigger = get(chip), list = get('#content')
      trigger.scrollIntoView({block:'center'})
      const start = trigger.getBoundingClientRect().top, scroll = list.scrollTop
      trigger.click()
      const panel = get('#stock-picker:popover-open'), rect = panel.getBoundingClientRect()
      check(rect.width && rect.top>=0 && rect.left>=0 && rect.bottom<=height && rect.right<=width,
            'Color picker outside window at '+width)
      input('#cp-alpha','128')
      check(get('#stock-picker [aria-label="Hex color"]').value.endsWith('80'), 'Picker opacity')
      get('#stock-picker .actions [data-cp-cancel]').click()
      check(get(value).value===original && list.scrollTop===scroll && trigger.getBoundingClientRect().top===start,
            'Cancel should leave the field and scroll position unchanged')
    }
    input(value,'$')
    const dot = get('#stock-vars:popover-open .stock-chip')
    check(win.getComputedStyle(dot).borderRadius==='50%' && dot.offsetWidth===dot.offsetHeight,
          'Circular variable preview')
    get('#stock-vars [role=option]').click()
    check(get(value).value.startsWith('$') && get(value).value.length>1, 'Variable selection')
    get(chip).click()
    input('#cp-alpha','128')
    get('[data-cp-apply]').click()
    check(get(value).value.endsWith('80') && !get('.stock-key [data-stock-reset]').hidden,
          'RGBA edit and reset beside the key')
    get('[data-stock-reset]').click()
    check(get(value).value===original, 'Restore the original color')
    input('[data-filter=stock]', 'preferences.display.quality')
    get('[data-stock-enum]').click()
    get('#option-list button:last-child').click()
    bay.go('islands',true)
    const press = action => get('[data-act="'+action+'"]').click()
    const field = '[data-store=islandName]'
    press('browseIslands')
    input('.region-directory input','no such island')
    check(!get('.region-directory p').hidden, 'Empty island search')
    input('.region-directory input','aLpInE')
    check(doc.querySelectorAll('.region-results button:not([hidden])').length===1,'Search by island name')
    get('.region-results button:not([hidden])').click()
    check(get('.region-heading h2').textContent.includes('Alpine'), 'Open island from search')
    press('browseIslands')
    press('selectRegion:0')
    press('landmark:0')
    check(get('.region-footer strong').textContent === 'Seaside Studio', 'Select a landmark')
    press('newRegion')
    const views = [...doc.querySelectorAll('.region-landscapes img')]
    check(views.length === 5 && views.every(image=>offlineAsset(image.src)), 'Landscape previews')
    input(field,'  PuFfin BaY  ')
    press('saveRegion')
    check(get(field).getAttribute('aria-invalid') === 'true', 'Reject duplicate island names')
    input(field,'Driftwood & Moss')
    press('landscape:autumn')
    get('[data-set="islandStarter:0"]').click()
    press('saveRegion')
    check(doc.body.dataset.view === 'hud', 'Create and visit an island')
    bay.go('islands')
    check(get('.region-heading h2').textContent === 'Driftwood & Moss' && !doc.querySelector('.region-point'), 'Open meadow')
    press('editRegion')
    check(get('[data-act="landscape:autumn"]').getAttribute('aria-pressed') === 'true', 'Keep landscape when editing')
    press('cancelRegion')
    press('travel:build')
    check(doc.body.dataset.view === 'builder', 'Build at a map pin')
    bay.go('bag',true)
    check(get('#content [data-go=style]') && get('#content [data-go=plugin_content]'),'Pockets offers Outfits and Add-ons')
    bay.go('build',true)
    get('[data-act="buildSection:Studio"]').click()
    for (const kind of ['whiteboard','conference_table','meeting_banner','handout']) {
      const piece=get('[data-build-piece="'+kind+'"] .miniature')
      check(offlineAsset(piece.style.backgroundImage.slice(5,-2)), 'A stock Studio piece uses local art for '+kind)
    }
    get('[data-act="buildSection:Media"]').click()
    check(get('[data-build-piece=meeting_tv] .miniature'),'Media includes the stock Conference TV')
    bay.go('conference_tv',true)
    get('[data-go=conference_tv_sources]').click()
    check(doc.body.dataset.view==='conference_tv_sources','Share screen opens the window picker')
    keydown(doc.activeElement,'Escape')
    check(doc.body.dataset.view==='conference_tv','Esc returns to the TV')
    get('[data-go=conference_tv_sources]').click()
    get('[data-act="projectConferenceTv:0"]').click()
    check(doc.body.dataset.view==='conference_tv' && get('.conference-tv-panel p').textContent.includes('Sharing Calculator'),
          'Choosing an app shares its window on the Conference TV')
    get('[data-act=stopConferenceTv]').click()
    check(!doc.querySelector('[data-act=stopConferenceTv]') && offlineAsset(get('.conference-tv-picture img').src),
          'Stop sharing restores the TV artwork')
    bay.go('guide-navigation',true)
    get('[data-act="conferenceTvExample:empty"]').click()
    get('[data-go=conference_tv_sources]').click()
    check(get('.conference-tv-sources').textContent.includes('Open an app on this workspace'),
          'The empty picker explains where to open a window')
    for (const [width,height] of [[1920,1080],[580,510]]) {
      frame.width = width
      frame.height = height
      frame.getBoundingClientRect()
      for (const dark of appearances) {
        bay.go('appearance',true)
        appearance(dark)
        bay.go('desktop',true)
        selectComputer('Personal')
        check(!doc.querySelector('.desktop-sample-window'), 'A computer may have no open windows in Work Focus')
        check(get('[data-dock=launcher]'), 'Work Focus keeps the app launcher')
        selectComputer('Work')
        bay.go('browser',true)
        check(get('#content').textContent.includes('New tab') &&
              !get('#content').textContent.includes('Island journal'), 'Browser starts on New tab')
        doc.body.dispatchEvent(new win.KeyboardEvent('keydown',{key:' ',ctrlKey:true,altKey:true,bubbles:true}))
        const search=get('#launcher-query'), app=get('.launcher-app-background')
        const field=search.getBoundingClientRect(), windowBounds=app.getBoundingClientRect()
        const x=field.left+field.width/2, y=field.top+field.height/2
        check(x>windowBounds.left && x<windowBounds.right && y>windowBounds.top && y<windowBounds.bottom &&
              doc.elementFromPoint(x,y)===search && doc.activeElement===search && get('#world-hud').inert,
              'Launcher is visible and interactive above the open browser at '+width)
        get('main').click()
        check(doc.body.dataset.view==='browser', 'Dismissing the Launcher restores the browser')
        bay.go('build',true)
        check(!bay.ids.includes('patterns') && !doc.querySelector('#content [data-go=patterns]'),
              'Builder has no pattern editor')
        bay.go('style',true)
        check(!doc.querySelector('#content [data-go=patterns]'), 'Outfits has no pattern editor')
        bay.go('integrations')
        check(!doc.querySelector('#content [data-go=home_assistant]'), 'Home Assistant settings belong to Plugins')
        get('#content [data-go=plugins]').click()
        get('#content [data-go=home_assistant_settings]').click()
        get('#content [data-go=home_assistant]').click()
        check(get('.home-dashboard').scrollWidth <= get('.home-dashboard').clientWidth+1, 'Home Assistant layout fits')
        get('[data-act="selectHome:1"]').click()
        check(get('#homeLevel').step === '25', 'Fan exposes supported speed increments')
        check(get('[data-act=applyHomeLevel]').disabled, 'Apply waits for a speed change')
        input('#homeLevel', get('#homeLevel').value === '75' ? '50' : '75')
        check(!get('[data-act=applyHomeLevel]').disabled, 'Editing a speed enables Apply')
        press('applyHomeLevel')
        check(get('[data-act=applyHomeLevel]').disabled, 'Apply returns to the saved sample speed')
        bay.go('home_assistant_settings',true)
        get('[data-key=homePlugin]').click()
        check(!doc.querySelector('#content [data-go=home_assistant]'), 'Disabled plugin has no settings action')
        bay.go('devices',true)
        check(!doc.querySelector('[data-act="selectDevice:home_assistant"]'), 'Disabled plugin is absent from Devices')
        const directory=get('.device-list'), details=get('.device-panel'), book=get('#book')
        if(width===1920){
          check(details.offsetTop===0 && details.offsetLeft>book.offsetWidth &&
                details.offsetWidth===book.offsetWidth && details.offsetHeight===book.offsetHeight,
                'Device settings have their own equal-sized sheet')
          check(!details.querySelector('.device-actions') && doc.querySelector('#content [data-act="connection:printer"]'),
                'Pair printer belongs to the directory')
        }else{
          check(details.hidden, 'Compact Devices starts with the directory')
          get('[data-act="connection:printer"]').click()
          check(!details.hidden && details.querySelector('[data-store=deviceHost]'), 'Open pairing from the directory')
          bay.back()
          check(details.hidden && directory.offsetWidth>0, 'Cancel pairing returns to the directory')
          get('[data-act="selectDevice:printer_camera"]').click()
        }
        const tile=win.getComputedStyle(get('.device-tools > div'))
        const rootStyle=win.getComputedStyle(doc.body)
        check(parseFloat(tile.borderTopWidth)>0 && tile.borderTopColor!==tile.backgroundColor &&
              rootStyle.getPropertyValue('--card-outline').trim(), 'Printer readings have distinct card edges')
        if(width!==1920)get('.device-back button').click()
        input('[data-filter=devices]', 'wat')
        get('[data-filter=devices]').dispatchEvent(new win.KeyboardEvent('keydown',{key:'Enter',bubbles:true}))
        check(!details.hidden && details.querySelector('[data-pick=watch_band]') &&
              get('[data-act="selectDevice:watch"]').getAttribute('aria-pressed')==='true',
              'Enter embeds the matching plugin controls')
        check(details.scrollWidth<=details.clientWidth+1 && directory.isConnected,'Device panel fits and retains its directory')
        if(width!==1920)bay.back()
        check(get('[data-filter=devices]').value==='wat' && directory.offsetWidth>0,'Keep the filter on return')
        input('[data-filter=devices]', '')
        get('[data-act="selectDevice:printer_camera"]').click()
        get('.device-panel [data-act="connection:edit"]').click()
        check(details.querySelector('[data-store=deviceName]') && directory.isConnected, 'Edit in the details pane')
        bay.back()
        check(details.querySelector('.device-tools'), 'Cancel returns to the printer')
        check(!book.textContent.includes('Add dashboard') && !details.textContent.includes('Manage plugins'),
              'The printer has only its own actions')
        bay.go('hud',true)
        get('.bay-hit[data-go=device_detail]').click()
        check(!details.isConnected && Math.abs(book.offsetLeft+book.offsetWidth/2-width/2)<1 &&
              Math.abs(book.offsetTop+book.offsetHeight/2-height/2)<1, 'The physical printer opens centered at '+width)
        get('#content [aria-label="View printer camera"]').click()
        const frame=get('.printer-camera-frame'), image=frame.querySelector('img')
        check(offlineAsset(image.src) && parseFloat(win.getComputedStyle(image).borderRadius)>0,
              'The camera frame contains an offline picture with rounded corners')
        get('#device-back').click()
        check(doc.body.dataset.view==='device_detail', 'Camera Back restores the physical printer panel')
        get('#content [data-act="connection:link"]').click()
        get('#content [data-act=toggleDeviceLink]').click()
        check(get('.device-unlinked [data-pick=savedPrinter]') && get('.device-unlinked [data-act=linkWorldPrinter]'),
              'The unlinked prop offers existing printers and a linking action')
        get('.device-unlinked [data-act=linkWorldPrinter]').click()
        check(get('#content .printer-job') && !details.isConnected, 'Linking returns to the centered printer panel')
        bay.go('home_assistant_settings',true)
        get('[data-key=homePlugin]').click()
        get('#content [data-go=home_assistant]').click()
        check(get('.home-dashboard'), 'Re-enabled plugin opens the sample connection')
      }
    }
    get('#content [data-go=home_disconnect]').click()
    press('forgetHome')
    input('[data-store=homeAddress]', 'http://home.local:8123')
    check(get('#home-token').type==='password', 'Pairing uses a masked sample token field')
    input('#home-token', 'demo-only')
    check(!get('[data-home-consent]').hidden, 'HTTP pairing asks for consent')
    press('connectHome')
    check(!doc.querySelector('.home-dashboard'), 'HTTP pairing waits for consent')
    get('[data-key=homeTrust]').click()
    press('connectHome')
    check(get('.home-dashboard') && !doc.querySelector('#home-token'), 'Consent allows simulated pairing and clears the form')
    for (const [width,height] of sizes) {
      frame.width=width
      frame.height=height
      frame.getBoundingClientRect()
      bay.go('hud',true)
      get('#world-hud [data-go="guide"]').click()
      for (const dark of appearances) {
        appearance(dark)
        for (const chapter of win.eval('chapterIds')) {
          bay.go(chapter,true)
          const panel=get('#content')
          check(doc.body.dataset.view==='guide' && panel.querySelector('button,h2') &&
                panel.scrollWidth<=panel.clientWidth+1, 'Guide chapter '+chapter+' at '+width)
        }
        const values=win.eval('values'), previousMotion=values.motion
        values.motion=false
        bay.go('guide-hud',true)
        const demo=get('.attention-scene')
        const show=()=>demo.dataset.routine
        press('attentionGap:side')
        if(get('[data-act=attentionRain]').getAttribute('aria-pressed')==='true') press('attentionRain')
        for(const act of ['fairy','knock']){
          press('attentionReplay')
          check(show()===act,'New requests take turns on the ground with '+act)
          check(demo.getAnimations({subtree:true}).some(a=>a.effect.getTiming().iterations===Infinity),
                'The '+act+' routine repeats while there is room')
        }
        press('attentionRain')
        check(show()==='knock','Rain keeps a knock that still has room')
        press('attentionReplay')
        check(show()==='umbrella','A fresh request in rain uses an umbrella')
        press('attentionGap:sky')
        check(show()==='balloons','Sky clearance makes room for the balloon torch')
        const torch=get('.attention-torch')
        const blink=torch.getAnimations()[0]
        check(blink,'The balloon torch has a blinking animation')
        blink.pause()
        const {duration,delay}=blink.effect.getTiming()
        for(const beat of [0,2,4,8,12,16,22,24,26]) {
          const units=beat>=8&&beat<=16?3:1
          for(const [at,lit] of [[beat+.5,true],[beat+units-.5,true],[beat+units+.5,false]]) {
            blink.currentTime=delay+duration*at/34
            check((parseFloat(win.getComputedStyle(torch).opacity)>.8)===lit,'SOS flash at '+at)
          }
        }
        const worker=get('.attention-worker'),rise=worker.getAnimations()[0]
        rise.pause()
        const place=progress=>{
          rise.currentTime=rise.effect.getTiming().duration*progress
          return worker.getBoundingClientRect()
        }
        const ground=place(.55),sky=place(1)
        check(Math.abs(ground.x-sky.x)<1&&sky.y<ground.y&&get('.attention-paw').getAnimations().length,
              'The worker waves after a vertical launch')
        press('attentionGap:side')
        const landing=worker.getAnimations()[0]
        check(landing?.animationName==='cue-land','The worker must land before changing position')
        landing.pause()
        landing.currentTime=landing.effect.getTiming().duration*.6
        const halfway=worker.getBoundingClientRect()
        check(Math.abs(halfway.x-sky.x)<1&&halfway.y>sky.y,'Vertical descent stays in the launch column')
        press('attentionGap:covered')
        check(show()==='waiting','A fully covered island pauses the cue')
        values.motion=previousMotion
        bay.go(win.eval('chapterIds').at(-1),true)
      }
      get('.pagefoot [data-do=next]').click()
      const tiles=get('.guide-tiles .device-tools').outerHTML
      get('[data-pick=guideRole]').click()
      get('#option-list button:first-child').click()
      check(get('.guide-page table').textContent.includes('$raised_outline'), 'Role inspector shows the source variable')
      get('[data-pick=guideRole]').click()
      get('#option-list button:nth-child(2)').click()
      check(get('.guide-page table').textContent.includes('$dialog_surface'), 'Inspect another role')
      press('guideFind::')
      get('[aria-label="Next results"]').click()
      check(!get('[aria-label="Previous results"]').disabled,'Variable pagination')
      input('[data-filter=guide-vars]', 'U.ACTION')
      check(get('.guide-results').textContent.includes('ui.metrics.button_action'), 'Find Paint metrics by name')
      input('[data-filter=guide-vars]', '$raised_outline')
      check(get('.guide-results').textContent.includes('card_outline'), 'Find roles by variable')
      get('[data-pick=guideGroup]').click()
      get('#option-list button:nth-child(3)').click()
      check(!get('.guide-results').textContent.includes('card_outline'), 'Filter to color definitions')
      bay.go('guide-symbols',true)
      input('[data-filter=guide-symbols]', 'camera')
      check(get('.guide-glyphs').textContent.includes('camera'), 'Search Ink symbols')
      bay.go('guide-buttons',true)
      const recipes = [...doc.querySelectorAll('.guide-recipes button')]
      check(recipes.length===7,'Show each Paint preset')
      const paint = win.getComputedStyle(doc.body)
      const edge = paint.getPropertyValue('--button-outline').trim()
      const tileEdge = paint.getPropertyValue('--button-tile-outline').trim()
      const outlined = button => win.getComputedStyle(button).borderTopWidth === edge
      const tileOutlined = button => win.getComputedStyle(button).borderTopWidth === tileEdge
      check(edge==='2px' && recipes.every(outlined) &&
            [...doc.querySelectorAll('.guide-page .chunk:disabled,.guide-page .round')].every(outlined),
            'Label, round and disabled buttons use the same outline')
      const close = win.getComputedStyle(get('#close'))
      check(close.borderRadius==='50%' && close.boxShadow.includes('inset') && close.boxShadow.includes(', rgba'),
            'The stock close button is round and has a bottom bevel and shadow')
      press('guideJump:sink-motion')
      check(get('#sink-motion')===doc.activeElement, 'Guide opens the kitchen sink example')
      const focused = win.getComputedStyle(get('.state-grid .show-focus'))
      check(focused.outlineStyle==='solid' && parseFloat(focused.outlineOffset)>0 &&
            focused.outlineColor!==focused.borderTopColor,
            'Keyboard focus remains visible outside the button edge')
      bay.go('guide-fields',true)
      check(tileEdge==='3px' && [...doc.querySelectorAll('.guide-page .choice')].every(tileOutlined) &&
            [...doc.querySelectorAll('.guide-page :is(.field,.switch)')].every(outlined) &&
            get('.guide-page .choice[aria-pressed=true] .mark').getClientRects().length,
            'Choices have a stronger outline and the selection keeps its mark')
      bay.go('devices',true)
      if(get('.device-panel').hidden)get('[data-act="selectDevice:printer_camera"]').click()
      check(get('.device-panel .device-tools').outerHTML===tiles,'Guide and printer share the same tiles')
    }
    const intersects = (a,b) => a.left<b.right && a.right>b.left && a.top<b.bottom && a.bottom>b.top
    for (const [width,height] of sizes) {
      frame.width=width
      frame.height=height
      frame.getBoundingClientRect()
      const values=win.eval('values')
      values.dockposition=1
      values.motion=true
      for (const theme of [0,1]) {
        values.theme=theme
        bay.go('hud',true)
        if (doc.body.classList.contains('dark')) {
          const settings = win.getComputedStyle(get('#resume'))
          const cap = win.getComputedStyle(get('#resume kbd'))
          check(settings.borderTopColor===cap.backgroundColor && cap.borderTopWidth==='0px',
                'Dark HUD settings and its keycap use the stock dark rim at '+width)
        }
        if (!doc.querySelector('.held-slot button')) get('.inventory-row [data-act^="equip:"]').click()
        const notice = get('#notice')
        win.toast('package.json   ·   Puffin Bay   ·   Ctrl + Z')
        const placed = notice.getBoundingClientRect()
        const held = get('.held-slot button').getBoundingClientRect()
        const pockets = get('.inventory-row').getBoundingClientRect()
        const corners = [...doc.querySelectorAll('.hud-corner.top .hud-key:not([hidden]),.hud-home,.reference-row,#resume,.app-dock,.addon-status')]
          .map(el=>el.getBoundingClientRect()).filter(box=>box.width&&box.height)
        check(doc.body.dataset.pockets==='top' && pockets.bottom < height/2 && held.top >= pockets.bottom &&
              !corners.some(box=>intersects(box,pockets)||intersects(box,held)),
              'Auto pockets sit at the top clear of the dock and corners at '+width+' in appearance '+theme)
        check(win.getComputedStyle(notice).visibility==='visible' && placed.top >= 0 && placed.left >= 0 && placed.right <= width &&
              placed.bottom <= height && !intersects(placed,held) &&
              !intersects(placed,get('.app-dock').getBoundingClientRect()) &&
              !intersects(placed,get('.inventory-row').getBoundingClientRect()),
              'Toast clears the held item, pockets and dock at '+width+' in appearance '+theme)
        bay.go('settings')
        const message='A longer island notification with enough text to wrap across more than one line in the toast.'
        win.toast(message)
        const settings = notice.getBoundingClientRect()
        const blocked=win.getComputedStyle(notice).visibility==='hidden'
        check((width < 1920 && blocked) || (!blocked && settings.top >= 0 && settings.bottom <= height &&
              !intersects(settings,get('#book .sheet').getBoundingClientRect())),
              'Long toast leaves Settings clear at '+width+' in appearance '+theme)
        if (blocked) {
          bay.go('hud',true)
          check(notice.textContent.includes(message),'Latest island notification remains available on the HUD')
        }
      }
    }
    const values=win.eval('values')
    values.pockets=2
    bay.go('hud',true)
    check(doc.body.dataset.pockets==='bottom' && get('.inventory-row').getBoundingClientRect().top > frame.height/2,
          'Bottom keeps the pockets at the bottom with a bottom dock')
    values.pockets=0
    bay.go('hud',true)
    const shortcut = get('.hud-corner.top [data-go]')
    contextmenu(shortcut)
    check(doc.body.dataset.view === 'hud_shortcuts' && get('[data-hud-selected]').dataset.hudSelected === shortcut.dataset.go,
          'Right-click opens Edit HUD at the selected shortcut')
    bay.go('hud',true)
    check(!['phone','projects','meetings','camera','tuner'].some(id=>bay.ids.includes(id)), 'Retired routes are absent')
    get('.hermes-visitor').click()
    check(doc.body.dataset.view==='hud' && get('.hermes-visitor').getAttribute('aria-label')==='Open Hermes dashboard',
          'Hermes advertises the official dashboard from the island')
    bay.go('guide-plugins',true)
    get('[data-act=hermesSetup]').click()
    check(get('.hermes-visitor.hermes-setup').getAttribute('aria-label')==='Set up Hermes',
          'An unconfigured Hermes approaches the player with the setup action')
    get('.hermes-visitor').click()
    check(doc.body.dataset.view==='hud' && get('#notice').textContent.includes('hosted browser'),
          'Hermes setup opens the official Webapp in the hosted browser')
    bay.go('guide-plugins',true)
    get('[data-act=hermesActivity]').click()
    check(doc.querySelectorAll('.hermes-helper').length===2 &&
          get('.hermes-helper').getAttribute('aria-label')==='Open Hermes dashboard · Subagent',
          'Delegated Hermes subagents have their own island visitors and dashboard action')
    bay.go('hermes_settings',true)
    get('[data-key=hermesPlugin]').click()
    bay.go('hud',true)
    check(!doc.querySelector('.hermes-visitor'),'Disabling Hermes hides the island visitor')
    bay.go('hermes_settings',true)
    get('[data-key=hermesPlugin]').click()
    bay.go('hud',true)
    bay.go('guide-navigation',true)
    get('[data-go=window_settings_stock]').click()
    check(get('#heading').textContent.trim()==='Window layout' && get('.window-example').classList.contains('live-desktop') &&
          [...doc.querySelectorAll('[data-stock]')].every(row => /^desktop\.(layout|windows)\./.test(row.dataset.path)),
          'Hosted layout settings show the scoped fields and live preview')
    bay.go('guide-navigation',true)
    get('[data-go=dock_settings_stock]').click()
    check(get('#heading').textContent.trim()==='Customize dock' && get('#desktop-stock-scroll') &&
          [...doc.querySelectorAll('[data-stock]')].every(row => row.dataset.path.startsWith('desktop.dock.')),
          'Hosted dock settings show only stock dock fields')
    bay.go('guide-navigation',true)
    get('[data-act="nativeExample:bluetooth:empty"]').click()
    check(get('.native-radio').textContent.includes('No devices found'), 'Bluetooth shows the powered empty state')
    get('[data-act="confirmConnection:bluetooth:power"]').click()
    check(get('.native-radio').textContent.includes('disconnects all active connections') && !doc.querySelector('dialog[open]'),
          'The wireless confirmation stays inside its settings page')
    keydown(doc.activeElement,'Escape')
    check(get('.native-radio').textContent.includes('No devices found'), 'Escape returns to the Bluetooth list')
    bay.go('guide-navigation',true)
    get('[data-act="nativeExample:sound:single"]').click()
    get('[data-act="chooseComputerAudio:output"]').click()
    check(get('.native-picker').textContent.includes('Built-in Audio Analog Stereo') && !doc.querySelector('dialog[open]'),
          'The native output picker stays within Computer settings')
    get('[data-act=cancelNativeSettings]').click()
    get('[data-act="systemTab:3"]').click()
    get('[data-act=chooseComputerZone]').click()
    input('#preview-zone-query','tokyo')
    check(doc.querySelectorAll('[data-zone]:not([hidden])').length===1 && get('[data-zone="Asia/Tokyo"]'),
          'Time zones can be filtered in place')
    bay.go('share_picker',true)
    get('[data-act="previewShareSource:window"]').click()
    check(get('[data-act=previewShareConfirm]').disabled && doc.activeElement===get('[data-act=previewShareCancel]'),
          'Sharing starts with Cancel focused and requires explicit consent')
    const shareList=get('.share-list')
    const windowChoices=[...shareList.querySelectorAll('.share-choice')]
    check(windowChoices.length===3 && shareList.scrollHeight===shareList.clientHeight,
          'The share picker shows all three windows without scrolling')
    keydown(doc.activeElement,'ArrowDown')
    keydown(doc.activeElement,'ArrowDown')
    check(doc.activeElement===windowChoices[1] && windowChoices[1].querySelector('strong').textContent==='Meeting notes.txt',
          'Arrow keys reach another window by its title')
    windowChoices[1].click()
    const pickerWidth=frame.width,pickerHeight=frame.height
    frame.width=390
    frame.height=380
    await new Promise(resolve=>win.requestAnimationFrame(()=>win.requestAnimationFrame(resolve)))
    windowChoices[2].focus()
    const lastChoice=windowChoices[2].getBoundingClientRect(), scrollBounds=shareList.getBoundingClientRect()
    check(shareList.scrollHeight>shareList.clientHeight && lastChoice.top>=scrollBounds.top-1 &&
          lastChoice.bottom<=scrollBounds.bottom+1 && get('[data-act=previewShareConfirm]').getBoundingClientRect().bottom<=380,
          'A short screen scrolls the focused window into view while Share stays visible')
    frame.width=pickerWidth
    frame.height=pickerHeight
    get('[data-act="previewShareSelect:window"]').click()
    check(windowChoices[1].getAttribute('aria-pressed')==='false' && windowChoices[0].getAttribute('aria-pressed')==='true',
          'Choosing a different window moves the selection')
    get('[data-act=previewShareConfirm]').click()
    check(get('.sharing-indicator').textContent.includes('Sharing Chrome'), 'Approved sharing shows a persistent indicator')
    const sharingWidth=frame.width,sharingHeight=frame.height
    const {theme:sharingTheme,dockposition:sharingDock,motion:sharingMotion}=values
    async function sharingLayout(top,width,height){
      await new Promise(resolve=>win.requestAnimationFrame(()=>win.requestAnimationFrame(resolve)))
      const banner=get('.sharing-indicator').getBoundingClientRect()
      check(banner.left>=0 && banner.right<=width && banner.top>=0 && banner.bottom<=height &&
        (top?banner.top<height/2:banner.bottom>height/2) &&
        !intersects(banner,get('.app-dock').getBoundingClientRect()) &&
        !intersects(banner,get('.inventory-row').getBoundingClientRect()),
        'Sharing fits on its chosen edge clear of the dock and pockets at '+width)
    }
    values.motion=true
    values.sharing=0
    for (const [width,height] of [[1920,1080],[1000,654],[390,844]]) {
      frame.width=width
      frame.height=height
      frame.getBoundingClientRect()
      for(const theme of [0,1])for(const dock of [0,1]){
        values.theme=theme
        values.dockposition=dock
        bay.go('hud',true)
        await sharingLayout(dock===1,width,height)
      }
    }
    values.dockposition=0
    bay.go('desktop_hud',true)
    get('[data-key=sharing][data-val="1"]').click()
    check(values.sharing===1,'Desktop & HUD updates the banner position during a share')
    bay.go('hud',true)
    await sharingLayout(true,390,844)
    get('[data-act=previewShareStop]').click()
    check(!doc.querySelector('.sharing-indicator'), 'Stop sharing clears the indicator')
    frame.width=sharingWidth
    frame.height=sharingHeight
    Object.assign(values,{theme:sharingTheme,dockposition:sharingDock,motion:sharingMotion,sharing:0})
    bay.go('file_picker',true)
    get('[data-act="previewFileMode:folder"]').click()
    check(get('[data-act=previewFileAccept]').disabled, 'The Linux file chooser requires selection')
    get('[data-act="previewFileChoice:Ferry"]').click()
    get('[data-act=previewFileCancel]').click()
    check(!doc.querySelector('dialog[open]'), 'Cancel closes the directory chooser')
    get('[data-act="previewFileMode:folder"]').click()
    get('[data-act="previewFileChoice:Ferry"]').click()
    get('[data-act=previewFileAccept]').click()
    check(get('#notice').textContent.includes('Ferry'), 'The directory chooser reports the selected folder')
    bay.go('system',true)
    get('[data-act=restartGameUpdate]').click()
    get('[data-do=restart_game]').click()
    bay.go('system',true)
    check(get('.game-update').textContent.includes('a57e061/dev'), 'System shows the new revision after restart')
    bay.go('display',true)
    check(get('#heading span').textContent==='Display rack' && doc.querySelectorAll('[data-rack-shelf]').length===3,
          'The organizer shows the rack and all three shelves')
    const piece = get('.rack-pocket'), pieceId = piece.dataset.rackItem
    piece.click()
    get('[data-act="rackPlace:2:1"]').click()
    check(get(`[data-rack-drop="2:1"][data-rack-item="${pieceId}"]`), 'Click a shelf to place an item from Pockets')
    doc.body.dispatchEvent(new win.KeyboardEvent('keydown',{key:'z',ctrlKey:true,bubbles:true,cancelable:true}))
    check(get(`.rack-pockets [data-rack-item="${pieceId}"]`), 'Ctrl + Z returns the item to Pockets')
    const front = get('.rack-stage img').src
    keydown(doc.body,'v')
    check(get('.rack-stage').getAttribute('aria-label') === 'Back of display rack' && get('.rack-stage img').src!==front,
          'V turns the rack to its other side')
    input('[data-rack-query]','no fixture matches')
    check(get('.rack-pockets').textContent==='No matching items.', 'Search filters small items in Pockets')
    bay.go('frame_display',true)
    check(get('.bay-picture').getAttribute('aria-label')==='Gallery frame', 'The photo-frame example opens separately')
    bay.go('machine',true)
    get('[data-act="chooseDelivery:photo:wire"]').click()
    check(get('.sorter-wire-header h2').textContent.includes('Pick a destination') && get('#book').hidden,
          'The sorter opens its destination picker on the island')
    keydown(doc.body,'w')
    check(get('.sorter-wire-places').style.getPropertyValue('--wire-y')==='22px', 'W moves the island picker')
    get('[data-act="swapDelivery:route"]').click()
    check(get('#heading span').textContent==='Send photographs to…' && get('[data-act="connectDelivery:plotter"]'),
          'All places lists containers compatible with photographs')
    get('[data-act="swapDelivery:wire"]').click()
    get('[data-wire-place=trunk]').click()
    check(doc.body.dataset.view==='machine' && get('.sorter-list .sorter-destination').textContent.includes('Travel chest'),
          'Choosing a place on the island connects the photograph route and returns to the sorter')
    bay.go('kitchen',true)
    check(doc.title.includes('Kitchen sink'), 'Kitchen sink did not open')
    tutorial()
    hudOverflow()
    breakwaterPackage()
    neutralUiPackage()
    gnomeUiPackage()
    placementTags()
    finish({screens:bay.ids.length, sizes, appearances:appearances.length, errors})
  } catch (error) {
    finish({errors:[...errors,error.stack || String(error)]})
  }
}
frame.width = 1920
frame.height = 1080
const previewSetup = `<script>
window.previewErrors = []
addEventListener('error', event => previewErrors.push(event.error?.stack || event.message))
// Drive the preview’s sample clock explicitly so the animation test owns each tick.
const realInterval = window.setInterval
window.setInterval = (callback, delay, ...args) => {
  if (callback.name === 'advanceWatchSample') {
    window.tickWatchSample = callback
    return 0
  }
  return realInterval(callback, delay, ...args)
}
const realTimeout = window.setTimeout
window.setTimeout = (callback, delay, ...args) => {
  if (callback.name === 'advanceGameUpdate') {
    window.tickGameUpdateSample = callback
    return 0
  }
  if (callback.name === 'finishTourAgentInstall') {
    window.finishTourAgentInstallSample = callback
    return 0
  }
  return realTimeout(callback, delay, ...args)
}
</scr`+`ipt>`
frame.srcdoc = PREVIEW_SOURCE.replace('<head>', '<head><base href="' + PREVIEW_URL + '">' + previewSetup)
</script>"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--browser", default=find_browser(), help="Path to a Chrome, Chromium or Edge executable")
    parser.add_argument("--preview", type=Path, default=PREVIEW, help="Path to the preview HTML to test")
    args = parser.parse_args()
    if not args.browser:
        parser.error("Install Chrome or Chromium, or specify its path with --browser")
    with tempfile.TemporaryDirectory(prefix="puffin-ui-") as folder:
        page = Path(folder) / "smoke.html"
        source = script_json(args.preview.read_text(encoding="utf8"))
        preview_url = script_json(args.preview.resolve().as_uri())
        page.write_text(HARNESS.replace("PREVIEW_URL", preview_url).replace("PREVIEW_SOURCE", source), encoding="utf8")
        with chromium(args.browser, (1920, 1080), response_timeout=90,
                      browser_args=("--disable-gpu",)) as (cdp, _):
            target = cdp.call("Target.createTarget", url=page.as_uri())["targetId"]
            session = cdp.call("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
            browser_page = Page(cdp, session)
            deadline = time.monotonic() + 90
            while time.monotonic() < deadline:
                marker = browser_page.evaluate("document.querySelector('body > pre')?.textContent")
                if marker:
                    break
                time.sleep(0.1)
            else:
                raise SystemExit("Timed out waiting for the offline preview smoke report.")
        report = json.loads(marker)
        if report["errors"]:
            raise SystemExit("\n".join(report["errors"]))
        print(f"UI preview passed {report['screens']} screens at {len(report['sizes'])} viewport sizes "
              f"in {report['appearances']} appearances")


if __name__ == "__main__":
    main()
