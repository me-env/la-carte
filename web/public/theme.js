// Applies the stored theme before the CSS loads, so dark and forest never paint light first (spec 034, web-app.md §2).
// System = no attribute. External file: the CSP allows no inline script.
try {
  const theme = localStorage.getItem("theme");
  if (theme === "light" || theme === "dark" || theme === "forest") document.documentElement.dataset.theme = theme;
} catch {
  // Storage blocked: System.
}
