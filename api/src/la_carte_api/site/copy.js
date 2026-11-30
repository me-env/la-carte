// Specs 033e, 033f. No network, no storage, never navigates. [data-copy]: copies the target's
// text inside the click; "Copied" 2 s. [data-share]: the share sheet, else a copy. Without the
// APIs, buttons stay hidden.
const flash = (control, label, text) => {
  control.textContent = text;
  clearTimeout(control.reset);
  control.reset = setTimeout(() => {
    control.textContent = label;
  }, 2000);
};
if (navigator.clipboard) {
  document.documentElement.classList.add("can-copy");
  for (const control of document.querySelectorAll("[data-copy]")) {
    const label = control.textContent;
    const isButton = control.tagName === "BUTTON";
    control.hidden = false;
    control.addEventListener("click", () => {
      const block = document.getElementById(control.dataset.copy);
      const copied = navigator.clipboard.writeText(block.textContent);
      copied.then(() => isButton && flash(control, label, "Copied"), () => {});
    });
  }
}
if (navigator.share || navigator.clipboard) {
  for (const control of document.querySelectorAll("[data-share]")) {
    const label = control.textContent;
    control.hidden = false;
    control.addEventListener("click", () => {
      const url = document.getElementById(control.dataset.share).textContent;
      if (navigator.share) return navigator.share({ url }).catch(() => {});
      const copied = navigator.clipboard.writeText(url);
      copied.then(() => flash(control, label, "Link copied"), () => {});
    });
  }
}
