if(!guide&&startAt){
  if(cats.includes(startAt))cat=cats.indexOf(startAt)
  else if(startAt==='trial_apps')view='computer'
  else if(screens.has(startAt))view=startAt==='confirm_quit'?(previewWsl?'settings':'system_panel'):startAt
  closed=fieldModes.includes(view)
}
beginMenu()
const bay = {go,manual,category,back,layout,changed,stepCategory,key,tutorialKey,launcherShortcut,isSettings,panel,openNavigation,nativeCanvasScale,hudOverflowOpen:()=>!!hudOverflow,hudOverflowKey,currentView:()=>guide?'guide':view,settingsMenu:()=>!guide&&!closed&&(isSettings()||settingsDetail()),toast:showToast,unmute:()=>muted.clear(),ids:[...screens.keys()]}

render()
if (startAt === 'trial_apps') trialApps()
if (startAt === 'motion-states') jumpTo('sink-motion')
addEventListener('hashchange',()=>bay.go(location.hash.slice(1)||'hud',true))
