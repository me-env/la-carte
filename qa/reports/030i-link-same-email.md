# QA: 030i Apple and Google with the same email sign in to the same account

Verdict: PASS
Date: 2026-12-01 · Branch `link-email`, implementation 997264c
Runs: none (no screen changes; spec says pytest only, no UI tests or screenshots)
Commands: `scripts/api-test.sh` (pass: ruff, 916 pytest passed, fake sign-in OK)

## Acceptance criteria
| # | Result | Evidence |
|---|---|---|
| 1 | PASS | `test_apple.py::test_apple_and_google_with_the_same_email_link` (Google `ann@example.com`, note, native Apple `Ann@Example.com` → 200, same `id`, note in deck, identities `[apple, google]`, Apple refresh token kept, no `/auth/revoke`); `test_oauth.py::test_another_provider_with_the_same_email_links` at `resolve_account` level; live check below |
| 2 | PASS | same test (Apple `bob` first, Google `/oauth/callback` → `code`, same `id`, 2 identities); deck content added by QA in `test_a_second_apple_id_with_the_same_email_is_refused` (Google after Apple reads the Apple deck's note) |
| 3 | PASS | `test_apple_web.py::test_apple_on_the_web_links_to_a_google_account` (form_post callback → code → same `id`, 2 identities, refresh token kept, no revoke) |
| 4 | PASS | `test_apple.py::test_an_unverified_email_never_links` (Apple `email_verified: "false"` → `sign_in_failed`; Google `email_verified: false` → `unverified_email`; row counts unchanged, other account keeps 1 identity) |
| 5 | PASS | `test_apple.py::test_hide_my_email_after_google_is_another_account` (different `id`, empty deck) |
| 6 | PASS | Google g1→g2 and linked-account third identity (both providers): `test_apple_and_google_with_the_same_email_link` + `test_oauth.py::test_another_provider_with_the_same_email_links`. Apple a1→a2 on an Apple-only account was not asserted: QA added `test_apple.py::test_a_second_apple_id_with_the_same_email_is_refused` (`email_in_use`, counts unchanged, no `a2` row, grant revoked) |
| 7 | PASS | `test_apple.py::test_deleting_a_linked_account_deletes_both_identities` (one revoke with the stored Apple token; users/identities/tokens/notes all 0; re-sign-in with either provider → fresh empty account) |
| 8 | PASS | `test_apple.py::test_the_owner_claims_with_one_provider_and_links_the_other[google|apple]` |
| 9 | PASS | `/me.provider == "google"` in the AC 1 test, `"apple"` for the reverse; `deck.me` orders by `created_at` |
| 10 | PASS | `grep -rn "use_google\|use_apple" api/src` finds nothing |

Mutation check: with `oauth.py` reverted to the pre-030i version, the 7 linking tests (incl. the QA one) fail; restored after.

## Live-ish end-to-end
A real uvicorn server on a file SQLite database, driven over HTTP (Google and Apple upstreams faked with the
tests' `FakeGoogle` / `FakeApple`): Google PKCE sign-in as `ann@example.com` → `POST /notes` 201 → native
`POST /oauth/apple` with `Ann@Example.COM` → 200; Apple token's `/me` has the same `id`, `provider: "google"`,
`/notes` returns the note, 0 Apple revoke calls. Server stopped after.

## Visual review
N/A (no screen changes).

## Bugs
None.
