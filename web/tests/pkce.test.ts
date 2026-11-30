import { describe, expect, it } from "vitest";
import { challenge, makeState, makeVerifier } from "../src/lib/pkce";

describe("pkce", () => {
  it("makes a 64-character base64url verifier and a 43-character state", () => {
    expect(makeVerifier()).toMatch(/^[A-Za-z0-9_-]{64}$/);
    expect(makeState()).toMatch(/^[A-Za-z0-9_-]{43}$/);
    expect(makeVerifier()).not.toBe(makeVerifier());
  });

  it("computes the S256 challenge (RFC 7636 appendix B)", async () => {
    expect(await challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")).toBe(
      "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
    );
  });
});
