(() => {
  document.querySelector("style[data-nooked-popout]")?.remove();
  for(const v of document.querySelectorAll("video[data-nooked-video]")){
    v.controls = v.getAttribute("data-nooked-video") === "on";
    v.removeAttribute("data-nooked-video");
  }
  for(const p of document.querySelectorAll("[data-nooked-ancestor]"))
    p.removeAttribute("data-nooked-ancestor");
})();
