// PKCE S256 and the OAuth `state` for the sign-in round trip (spec 034 decision 5, RFC 7636).

function base64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replaceAll("+", "-")
    .replaceAll("/", "_")
    .replace(/=+$/, "");
}

/** 48 random bytes = a 64-character verifier, within RFC 7636's 43–128. */
export function makeVerifier(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(48)));
}

/** 256 random bits. */
export function makeState(): string {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

export async function challenge(verifier: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
  return base64url(new Uint8Array(digest));
}
