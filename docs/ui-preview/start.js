if(!guide&&startAt){
  if(cats.includes(startAt))cat=cats.indexOf(startAt)
  else if(screens.has(startAt))view=startAt==='confirm_quit'?'system_panel':startAt
  closed=fieldModes.includes(view)
}
beginMenu()
const bay = {go,manual,category,back,layout,changed,turn,stepCategory,key,tutorialKey,launcherShortcut,isSettings,panel,openNavigation,nativeCanvasScale,hudOverflowOpen:()=>!!hudOverflow,hudOverflowKey,currentView:()=>guide?'guide':view,settingsMenu:()=>!guide&&!closed&&root==='settings',puffinArt:()=>artTile('puffin'),toast:showToast,unmute:()=>muted.clear(),ids:[...screens.keys()]}

render()
if (startAt === 'motion-states') jumpTo('sink-motion')
addEventListener('hashchange',()=>bay.go(location.hash.slice(1)||'hud',true))
