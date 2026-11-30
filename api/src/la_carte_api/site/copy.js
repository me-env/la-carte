// Spec 033c: the Copy buttons of /connect. Shows them, then copies a block's text on click.
// No network, no storage. Without the clipboard API the buttons stay hidden (select-all still works).
if (navigator.clipboard) {
  for (const button of document.querySelectorAll("button[data-copy]")) {
    button.hidden = false;
    button.addEventListener("click", async () => {
      const block = document.getElementById(button.dataset.copy);
      try {
        await navigator.clipboard.writeText(block.textContent);
      } catch {
        return; // denied or unavailable: the label stays "Copy"
      }
      button.textContent = "Copied";
      clearTimeout(button.reset);
      button.reset = setTimeout(() => {
        button.textContent = "Copy";
      }, 2000);
    });
  }
}
