// Settings (specs 003, 004, 016b, 030c, 041), the web port of iOS `SettingsFeature`: the account from `GET /me`, the
// theme, the card font options and the Ask AI app (this browser's preferences), sign out, and delete account behind its
// alert.

import { ApiError, type Api } from "../lib/api";
import { aiAppStorageKey, storedAIApp, type AIApp } from "../lib/askAI";
import type { CardTypeface } from "../lib/cardType";
import { applyTheme, storedTheme, type Theme } from "../lib/theme";
import type { Me } from "../lib/types";
import type { CardStyle } from "./cardStyle.svelte";

export interface SettingsEnvironment {
  /** Where the theme and AI app are kept (`localStorage`). */
  storage: Pick<Storage, "getItem" | "setItem">;
  /** Where the theme applies (<html>). */
  root: HTMLElement;
  /** The app's card font options, which Study reads. */
  cardStyle: CardStyle;
  /** `DELETE /oauth/session` (revokes the session family), then the sign-in screen. */
  signOut(): Promise<void>;
  /** No credential left: the app shows sign-in with "You were signed out." */
  onSignedOut(): void;
}

export class SettingsStore {
  me = $state<Me | null>(null);
  theme = $state<Theme>("system");
  aiApp = $state<AIApp>("vibe");
  isSigningOut = $state(false);
  isDeleteShown = $state(false);
  isDeleting = $state(false);
  /** The alert "Couldn't delete your account. Try again.", until OK. */
  deleteFailed = $state(false);

  constructor(
    private readonly api: Pick<Api, "me" | "deleteMe">,
    private readonly env: SettingsEnvironment,
  ) {
    this.theme = storedTheme(env.storage);
    this.aiApp = storedAIApp(env.storage);
  }

  get cardTypeface(): CardTypeface {
    return this.env.cardStyle.typeface;
  }

  get firstLetter(): boolean {
    return this.env.cardStyle.firstLetter;
  }

  /** The account row's title: the email, "Signed in" until `/me` answers. */
  get accountTitle(): string {
    return this.me?.email ?? "Signed in";
  }

  /** Which provider the account signs in with (030f decision 5); nothing until `/me` answers. */
  get accountDetail(): string | null {
    if (!this.me) return null;
    if (this.me.provider === "google") return "Signed in with Google";
    if (this.me.provider === "apple") return "Signed in with Apple";
    return "Signed in";
  }

  load() {
    this.api.me().then(
      (me) => (this.me = me),
      (error) => {
        // Anything else leaves "Signed in", as iOS.
        if (error instanceof ApiError && error.kind === "unauthorized") this.env.onSignedOut();
      },
    );
  }

  setTheme(theme: Theme) {
    this.theme = theme;
    applyTheme(theme, this.env.storage, this.env.root);
  }

  setCardTypeface(typeface: CardTypeface) {
    this.env.cardStyle.setTypeface(typeface);
  }

  setFirstLetter(on: boolean) {
    this.env.cardStyle.setFirstLetter(on);
  }

  setAIApp(app: AIApp) {
    this.aiApp = app;
    this.env.storage.setItem(aiAppStorageKey, app);
  }

  /** No confirmation (iOS). */
  async signOut() {
    if (this.isSigningOut) return;
    this.isSigningOut = true;
    await this.env.signOut();
  }

  requestDelete() {
    this.deleteFailed = false;
    this.isDeleteShown = true;
  }

  cancelDelete() {
    this.isDeleteShown = false;
  }

  dismissDeleteError() {
    this.deleteFailed = false;
  }

  /** `DELETE /me` through the first-party session; on 204 the session is revoked too and the sign-in screen shows. */
  async deleteAccount() {
    this.isDeleteShown = false;
    if (this.isDeleting) return;
    this.isDeleting = true;
    this.deleteFailed = false;
    try {
      await this.api.deleteMe();
    } catch (error) {
      this.isDeleting = false;
      if (error instanceof ApiError && error.kind === "unauthorized") return this.env.onSignedOut();
      this.deleteFailed = true;
      return;
    }
    await this.env.signOut();
  }
}
