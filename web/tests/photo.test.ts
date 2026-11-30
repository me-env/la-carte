// Person photos only reach <img> where the CSP lets them load (spec 034 decision 6).
import { describe, expect, it } from "vitest";
import { displayablePhoto } from "../src/lib/photo";

describe("displayablePhoto", () => {
  const origin = "http://127.0.0.1:8000";
  it("takes https URLs and this origin's own", () => {
    expect(displayablePhoto("https://example.com/a.jpg", origin)).toBe("https://example.com/a.jpg");
    expect(displayablePhoto(" http://127.0.0.1:8000/icon.png ", origin)).toBe("http://127.0.0.1:8000/icon.png");
  });
  it("refuses plain http elsewhere, other schemes and non-URLs", () => {
    for (const photo of ["http://example.com/a.jpg", "javascript:alert(1)", "data:image/png;base64,AA", "a.jpg", ""]) {
      expect(displayablePhoto(photo, origin)).toBeNull();
    }
    expect(displayablePhoto(undefined, origin)).toBeNull();
  });
  it("refuses a blob: URL even though its origin is this page's", () => {
    expect(displayablePhoto(`blob:${origin}/0b8a-4f2c`, origin)).toBeNull();
  });
});
