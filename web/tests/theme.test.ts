// The theme preference (spec 034 AC 38): stored under the iOS key, applied as data-theme, none for System.
import { describe, expect, it } from "vitest";
import { applyTheme, storedTheme } from "../src/lib/theme";

describe("theme", () => {
  it("reads the stored theme; System when missing or unknown", () => {
    expect(storedTheme({ getItem: () => null })).toBe("system");
    expect(storedTheme({ getItem: () => "sepia" })).toBe("system");
    expect(storedTheme({ getItem: () => "dark" })).toBe("dark");
  });

  it("stores and applies each theme; System clears the attribute", () => {
    const root = document.createElement("html");
    const stored = new Map<string, string>();
    const storage = { setItem: (key: string, value: string) => void stored.set(key, value) };
    for (const theme of ["light", "dark", "forest"] as const) {
      applyTheme(theme, storage, root);
      expect([root.dataset.theme, stored.get("theme")]).toEqual([theme, theme]);
    }
    applyTheme("system", storage, root);
    expect([root.hasAttribute("data-theme"), stored.get("theme")]).toEqual([false, "system"]);
  });
});
