// Fit a top-level playing HTML video to its own WebView2 window. An
// embedded player, a meeting or a non-video page can float as a full tab.
(() => {
  if (document.querySelector("style[data-nooken-popout]")) return;
  const candidates = Array.from(document.querySelectorAll('video'))
    .filter(v => !v.disablePictureInPicture && v.videoWidth > 0 && !v.ended)
    .sort((a,b) => Number(a.paused) - Number(b.paused) ||
       b.offsetWidth * b.offsetHeight - a.offsetWidth * a.offsetHeight);
  const video = candidates[0];
  if (!video) return;
  const style = document.createElement("style");
  style.dataset.nookenPopout = "";
  style.textContent = [
     "html,body{margin:0!important;background:#111!important;overflow:hidden!important}",
     "body *:not([data-nooken-video]){visibility:hidden!important}",
     "[data-nooken-ancestor]{transform:none!important;contain:none!important;filter:none!important;clip-path:none!important;overflow:visible!important;opacity:1!important;mask:none!important}",
     "video[data-nooken-video]{display:block!important;visibility:visible!important;position:fixed!important;inset:0!important;transform:none!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;object-fit:contain!important;background:#111!important;z-index:2147483647!important;pointer-events:auto!important}"
  ].join("\n");
  document.head.appendChild(style);
  let p = video.parentElement;
  while (p) {p.setAttribute("data-nooken-ancestor","");p=p.parentElement}
  video.setAttribute("data-nooken-video",video.controls ? "on" : "off");
  video.controls = true;
})();
