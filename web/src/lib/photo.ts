// Person photos are untrusted URLs (spec 034 decision 6): they only ever go into <img src>, and only where the page's
// CSP lets them load (`img-src 'self' https:`), so a plain-http photo shows the placeholder instead of a violation.

/** The URL to put in <img src>, or null: an https URL, or one on this page's own origin (the e2e photo). */
export function displayablePhoto(photo: string | undefined, origin: string): string | null {
  const text = photo?.trim() ?? "";
  try {
    const url = new URL(text);
    const sameOrigin = url.origin === origin && (url.protocol === "http:" || url.protocol === "https:");
    return url.protocol === "https:" || sameOrigin ? text : null;
  } catch {
    return null;
  }
}
