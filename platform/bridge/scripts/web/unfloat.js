(() => {
  document.querySelector("style[data-nooken-popout]")?.remove();
  for(const v of document.querySelectorAll("video[data-nooken-video]")){
    v.controls = v.getAttribute("data-nooken-video") === "on";
    v.removeAttribute("data-nooken-video");
  }
  for(const p of document.querySelectorAll("[data-nooken-ancestor]"))
    p.removeAttribute("data-nooken-ancestor");
})();
