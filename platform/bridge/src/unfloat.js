(() => {
  document.querySelector("style[data-puffin-popout]")?.remove();
  for(const v of document.querySelectorAll("video[data-puffin-video]")){
    v.controls = v.getAttribute("data-puffin-video") === "on";
    v.removeAttribute("data-puffin-video");
  }
  for(const p of document.querySelectorAll("[data-puffin-ancestor]"))
    p.removeAttribute("data-puffin-ancestor");
})();
