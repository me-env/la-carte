// Applies the stored theme before the CSS loads, so dark and forest never paint light first (spec 034, web-app.md §2),
// and the card font (spec 041), so Study never paints in the wrong face first.
// System = no attribute. External file: the CSP allows no inline script.
try {
  const root = document.documentElement;
  const theme = localStorage.getItem("theme");
  if (theme === "light" || theme === "dark" || theme === "forest") root.dataset.theme = theme;
  if (localStorage.getItem("cardFont") === "americanTypewriter") root.dataset.cardFont = "typewriter";
} catch {
  // Storage blocked: the defaults.
}
