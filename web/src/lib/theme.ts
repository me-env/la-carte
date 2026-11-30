// The theme (spec 004, web-app.md §2 "Themes"): System, Light, Dark or Forest, stored in `localStorage.theme` (the iOS
// key) and set as `data-theme` on <html> (none for System). `public/theme.js` applies the stored one before the CSS
// loads; Settings applies a new choice at once.

export type Theme = "system" | "light" | "dark" | "forest";

export const themes: { value: Theme; label: string }[] = [
  { value: "system", label: "System" },
  { value: "light", label: "Light" },
  { value: "dark", label: "Dark" },
  { value: "forest", label: "Forest" },
];

export const themeStorageKey = "theme";

/** The stored theme; System when there is none or it isn't one of ours. */
export function storedTheme(storage: Pick<Storage, "getItem">): Theme {
  const value = storage.getItem(themeStorageKey);
  return themes.some((theme) => theme.value === value) ? (value as Theme) : "system";
}

/** Stores `theme` and applies it to `root` (<html>) at once. */
export function applyTheme(theme: Theme, storage: Pick<Storage, "setItem">, root: HTMLElement) {
  storage.setItem(themeStorageKey, theme);
  if (theme === "system") delete root.dataset.theme;
  else root.dataset.theme = theme;
}
