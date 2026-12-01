# 030i — Apple and Google with the same email sign in to the same account

Status: ready
Owners: api-engineer → code-reviewer → qa-validator (pytest only; no client change)
Design reference: none (no screen changes)
Amends: 030 principle 4, 030b step "Account", 030e error list + AC 7, 030g step 4, `docs/architecture.md`.

## Goal
User decision 2026-12-01: "both login methods, if same mail, should link to the same account." Today a person who
signed up with Google and then taps Sign in with Apple (same email) is refused with "This email already has an
account. Use Continue with Google." After this spec they are signed in to their existing deck.

## User stories
- As the user, I signed up with Google; on the web I tap Continue with Apple with the same email and land in my deck.
- As the user, I signed up with Apple; Google with the same email opens the same deck.

## The rule (replaces 030 principle 4's collision rule)
An account is found by (provider, `sub`). **An account has at most one identity per provider** (so at most one
Apple and one Google). When a sign-in's (provider, `sub`) is unknown and its email equals an existing account's
email (`user.email`):

| That account has… | Result |
|---|---|
| no identity of this provider, and at least one of the other | **link**: a second `identity` row is added to it; signed in |
| an identity of this provider (another `sub`) | refused `email_in_use`, nothing written (unchanged) |
| no identity at all and the email is `LA_CARTE_OWNER_EMAIL` | owner claim (unchanged, 030a) |
| no identity at all, any other email | refused `email_in_use` (unchanged) |

- **Verified emails only.** Nothing new to add: both providers already refuse an unverified email before account
  resolution. Google: `email_verified is True` (`GoogleProvider._identity` → `unverified_email`). Apple:
  `email_verified in (True, "true")` in `_valid_apple_claims` (native and web; else `sign_in_failed`). A refused
  sign-in never reaches `resolve_account`, so it can never link.
- **Hide My Email.** An Apple relay address (`…@privaterelay.appleid.com`) never equals a Google email, so it
  gets its own account, as today. Linking those (different emails) stays backlog #68.
- **Comparison is case-insensitive**: both providers already casefold and trim the email into `VerifiedIdentity`,
  and `user.email` is stored casefolded, so equality on the stored values is the comparison. `Ann@Example.com`
  (Apple) links to `ann@example.com` (Google).
- **Order unchanged:** the allowlist check (`LA_CARTE_SIGNUP=allowlist`) still runs first; a known identity still
  updates `user.email` only when no other account holds the new email.
- **Accepted risk** (why this is safe enough): linking trusts each provider's verified-email claim, so whoever
  controls the address at either provider reaches the deck. That is the same trust a new sign-up already places in
  the email; no password exists to bypass. Google asserts `email_verified` for non-Gmail addresses verified at
  account creation; we accept that.

## Existing code paths
- **Data model: no change, no migration.** `identity` has primary key (provider, subject) and a plain `user_id`
  foreign key, so several identities per user are already allowed. The "one per provider" rule is enforced in
  `resolve_account` (the refusal above), not by a constraint.
- **`resolve_account`** (`oauth.py`): the `elif holder is not None` branch becomes: if the holder has an identity
  of `who.provider` or has none → `email_in_use`; else `user = holder` and fall through to adding the identity
  (with Apple's `provider_token` / `provider_client_id`). `use_google` / `use_apple` are no longer raised; drop
  them from `SignInRefused`'s comment.
- **Apple grant on refusal:** a linked Apple sign-in is a success, so its refresh token is kept on the new identity,
  not revoked (the refusal-revoke path in `oauth.py` is untouched and still runs for `email_in_use`).
- **`DELETE /me`: no change.** `revoke_provider_grants` already loops over every identity of the user with a
  `provider_token` and revokes the Apple one; `delete_account` already deletes all `Identity` rows of the user.
  Covered by AC 7.
- **`GET /me.provider`**: with two identities it returns the provider of the **oldest** identity (`order_by
  created_at`; today `.first()` with no order). Shape unchanged (`"apple" | "google" | null`). Showing both
  providers in Settings: out of scope.
- **Clients: no change.** iOS (`LiveAuthClient` `.useGoogle` / `.useApple`) and web (`session.ts` messages) keep
  their mappings; the API just stops emitting the two codes. Removing dead strings would touch two lanes and their
  tests for no user-visible gain. 030f AC 6 and 034 AC 3 stay true as written (they test the client mapping).

## Acceptance criteria
| # | Criterion (observable) | Validated by |
|---|---|---|
| 1 | Google sign-in as `ann@example.com`, add a note, then Apple sign-in (native `POST /oauth/apple`) with `Ann@Example.com` → 200 with tokens; `GET /me` with the Apple token has the same `id` and the note is in its deck; the user has 2 identity rows (google, apple); no Apple revoke call | pytest |
| 2 | The reverse: Apple first (native), then Google (`/oauth/callback`) with the same email → redirect with `code`; the Google tokens read the same `id` and deck; 2 identity rows | pytest |
| 3 | Apple on the web (030g `form_post` callback) with a Google account's email links the same way (the bug the user hit) | pytest |
| 4 | An unverified email never links: Google `email_verified: false` → `unverified_email`; Apple `email_verified: "false"` → `sign_in_failed`; in both cases the other provider's account still has exactly 1 identity and no user row is added | pytest |
| 5 | An Apple Hide My Email address (`x@privaterelay.appleid.com`, `is_private_email: "true"`) after a Google sign-in → a second, separate account (different `id`, empty deck) | pytest |
| 6 | Same provider, another `sub`, same email → `email_in_use`, nothing written (Apple: `a1` then `a2`; Google: `g1` then `g2`); also a linked account (Google + Apple) refuses a third identity of either provider | pytest |
| 7 | `DELETE /me` on a linked account → Apple's `/auth/revoke` called once with the stored Apple refresh token; afterwards both identity rows, the user and the deck are gone; signing in again with either provider creates a fresh, empty account | pytest |
| 8 | Owner row: an unclaimed owner row is claimed by the first verified sign-in with `LA_CARTE_OWNER_EMAIL` (either provider, as today); the other provider with the same email then links to it (same deck) | pytest |
| 9 | `GET /me.provider` on a linked account is the provider that created it (oldest identity) | pytest |
| 10 | The API never answers `use_google` / `use_apple` any more (no code path raises them; grep in `api/src` finds none) | review |

Tests to change: `test_apple.py::test_email_collisions_between_apple_and_google` (030e AC 7) becomes the link test
(AC 1, 2, 6); `test_oauth.py::test_another_provider_with_the_same_email_is_told_which_to_use` becomes
`test_another_provider_with_the_same_email_links` at the `resolve_account` level (AC 1, 2, 6 and the casefold
case). New: AC 3 in `test_apple_web.py`, AC 4, 5, 7, 8, 9 next to their 030b/030e neighbours.

## Screens & states
None. QA: run `scripts/api-test.sh`; no UI tests or screenshots (the clients' paths are the normal sign-in).

## TCA shape (iOS)
None.

## API / MCP changes
No new endpoint or field. Behaviour: `/oauth/callback` (Google and Apple web) and `POST /oauth/apple` sign in to
the existing account instead of answering `access_denied` + `use_google` / `use_apple`. Remaining
`error_description`s for `access_denied`: `cancelled`, `unverified_email`, `not_allowed`, `email_in_use`.
`GET /me.provider` = oldest identity's provider. MCP: none.

## Accessibility identifiers
None.

## Out of scope
- Linking identities with **different** emails (e.g. a Hide My Email relay), or adding a provider from Settings:
  backlog #68.
- Unlinking one provider, or showing both providers in Settings.
- Removing the `use_google` / `use_apple` strings from iOS and web.
