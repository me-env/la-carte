// Spec 033e: the copy controls of the /connect pages. With the clipboard API: marks <html> with
// "can-copy" (a link's label then reads "Copy URL and open …"), shows the hidden buttons, and on a
// click copies the target block's text, synchronously, before a link leaves. A link then follows
// itself: this script never navigates. A button reads "Copied" for 2 s. No network, no storage.
// Without the clipboard API nothing changes: buttons stay hidden, select-all still works.
if (navigator.clipboard) {
  document.documentElement.classList.add("can-copy");
  for (const control of document.querySelectorAll("[data-copy]")) {
    const label = control.textContent;
    const isButton = control.tagName === "BUTTON";
    control.hidden = false;
    control.addEventListener("click", () => {
      const block = document.getElementById(control.dataset.copy);
      const copied = navigator.clipboard.writeText(block.textContent);
      copied.then(() => {
        if (!isButton) return;
        control.textContent = "Copied";
        clearTimeout(control.reset);
        control.reset = setTimeout(() => {
          control.textContent = label;
        }, 2000);
      }, () => {}); // denied or unavailable: the label stays
    });
  }
}
