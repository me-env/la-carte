// Access tokens (spec 030d), the web port of iOS `AccessTokensFeature` + `CreateTokenFeature`: the list (the widget's
// `stats` tokens left out), revoke after "Revoke …?" (restored on failure), and the "New Token" sheet that shows a new token
// once. The token's value lives only in that sheet's `CreateTokenForm`: never stored, never logged; closing the sheet
// drops the form and the value with it.

import { ApiError, type Api } from "../lib/api";
import type { PersonalToken } from "../lib/types";

export interface TokensEnvironment {
  /** No credential left: the app shows sign-in with "You were signed out." */
  onSignedOut(): void;
  /** The clipboard (`navigator.clipboard.writeText`); rejects when the browser refuses. */
  copy(text: string): Promise<void>;
}

export type TokensPhase = "loading" | "loaded" | "failed";

export class TokensStore {
  tokens = $state<PersonalToken[]>([]);
  phase = $state<TokensPhase>("loading");
  /** The token "Revoke “<name>”?" asks about (web-app.md §13: one tap on the web is one gesture, so it asks). */
  revoking = $state<PersonalToken | null>(null);
  /** "Couldn't revoke the token. Try again.", until the next revoke. */
  revokeFailed = $state(false);
  /** The "New Token" sheet, while it is open. */
  form = $state<CreateTokenForm | null>(null);

  constructor(
    private readonly api: Pick<Api, "listTokens" | "createToken" | "revokeToken">,
    private readonly env: TokensEnvironment,
  ) {}

  load() {
    this.api.listTokens().then(
      (tokens) => {
        this.tokens = tokens.filter((token) => token.scope !== "stats");
        this.phase = "loaded";
      },
      (error) => {
        if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
        this.phase = "failed";
      },
    );
  }

  requestRevoke(token: PersonalToken) {
    this.revoking = token;
  }

  cancelRevoke() {
    this.revoking = null;
  }

  confirmRevoke() {
    const token = this.revoking;
    this.revoking = null;
    if (token) this.revoke(token.id);
  }

  /** Revokes at once; a failure puts the row back where it was and says so. */
  revoke(id: string) {
    const index = this.tokens.findIndex((token) => token.id === id);
    const token = this.tokens[index];
    if (!token) return;
    this.tokens = this.tokens.filter((other) => other.id !== id);
    this.revokeFailed = false;
    this.api.revokeToken(id).catch((error: unknown) => {
      if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
      if (error instanceof ApiError && error.kind === "notFound") return; // already gone
      const tokens = [...this.tokens];
      tokens.splice(Math.min(index, tokens.length), 0, token);
      this.tokens = tokens;
      this.revokeFailed = true;
    });
  }

  openForm() {
    this.form = new CreateTokenForm(this.api, {
      ...this.env,
      // The list shows it without its value, first (iOS `insert(at: 0)`).
      onCreated: (token) => {
        const listed = { ...token };
        delete listed.token;
        this.tokens = [listed, ...this.tokens];
      },
    });
  }

  /** Cancel or Done: the form, and the token's value with it, are gone. */
  closeForm() {
    this.form?.dispose();
    this.form = null;
  }
}

export type Expiry = "never" | "30" | "90" | "365";

export const expiries: { value: Expiry; label: string; days: number | null }[] = [
  { value: "never", label: "Never", days: null },
  { value: "30", label: "30 days", days: 30 },
  { value: "90", label: "90 days", days: 90 },
  { value: "365", label: "1 year", days: 365 },
];

/** Tokens don't expire unless the user picks an expiry (user, 2026-11-30; amends spec 034 AC 43 and iOS's 90 days). */
export const defaultExpiry: Expiry = "never";
export const maxNameLength = 60;
/** How long "Copied" / "Couldn't copy" replaces "Copy". */
export const copyNoticeDuration = 2000;

export class CreateTokenForm {
  name = $state("");
  expiry = $state<Expiry>(defaultExpiry);
  isCreating = $state(false);
  error = $state<string | null>(null);
  /** The new token, shown once. */
  value = $state<string | null>(null);
  copyNotice = $state<"Copied" | "Couldn't copy" | null>(null);

  private copyTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    private readonly api: Pick<Api, "createToken">,
    private readonly env: TokensEnvironment & { onCreated(token: PersonalToken): void },
  ) {}

  get canCreate(): boolean {
    return this.name.trim() !== "" && !this.isCreating;
  }

  /** Cancel, Esc and an outside click close the sheet only before a token exists and while none is being made (iOS
   *  `isDismissDisabled`): the shown token goes away by Done. */
  get canDismiss(): boolean {
    return this.value === null && !this.isCreating;
  }

  setName(name: string) {
    this.name = [...name].slice(0, maxNameLength).join("");
  }

  async create() {
    if (!this.canCreate) return;
    this.isCreating = true;
    this.error = null;
    const days = expiries.find((expiry) => expiry.value === this.expiry)?.days ?? null;
    try {
      const token = await this.api.createToken(this.name.trim(), days);
      this.value = token.token ?? null;
      this.env.onCreated(token);
    } catch (error) {
      if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
      // The name is checked here, so a 422 is the API's "At most 20 access tokens".
      this.error =
        error instanceof ApiError && error.kind === "invalid"
          ? "You have 20 tokens. Revoke one first."
          : "Couldn't create the token. Try again.";
    } finally {
      this.isCreating = false;
    }
  }

  async copy() {
    if (this.value === null) return;
    let copied: boolean;
    try {
      await this.env.copy(this.value);
      copied = true;
    } catch {
      copied = false;
    }
    this.copyNotice = copied ? "Copied" : "Couldn't copy";
    clearTimeout(this.copyTimer);
    this.copyTimer = setTimeout(() => (this.copyNotice = null), copyNoticeDuration);
  }

  dispose() {
    clearTimeout(this.copyTimer);
  }
}
