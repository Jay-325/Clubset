# Clubset Handoff

## GOAL

Complete Clubset Phase 3 Milestone 6 (M6): security-review the new table-privilege migration, fix/verify the Playwright E2E tests, complete real-browser accessibility verification, document email/Turnstile configuration gaps, and produce an accurate M6 completion handoff. This is a test-and-fix milestone — prove critical workflows, authorization boundaries, database behavior, and accessibility work in realistic local conditions, then fix any confirmed defects. Nothing is committed, pushed, deployed, or applied to production.

## CURRENT STATE

Branch `main`, HEAD `3ba2f74` ("m4"), 3 ahead of `origin/main` (`ca6d09b`). Working tree modified (all uncommitted). Local Supabase stack healthy (Postgres on 54322, API on 54321). Nothing committed, pushed, deployed, or applied to hosted production (Supabase project hibernated).

### Done and working

- `npm run typecheck` — PASS (exit 0)
- `npm run test` (Vitest) — 168/168 PASS
- `npm run build` — PASS (exit 0)
- `npm run check:sql` — 63/63 SQL files parse cleanly
- `npm run lint` — 14,909 errors / 14 warnings (baseline 14,910/14 pre-existing CRLF baseline; zero new errors)
- pgTAP suite via `npx supabase test db --local supabase/tests/` — 84/84 PASS
- Playwright E2E — **14/14 PASS** against the running local database (after code fixes below). Tests pass consistently when run against a database that has been running, NOT immediately after `supabase db reset --local`.
- Security review of `supabase/migrations/20261129000000_grant_table_privileges_to_authenticated.sql` — complete; documented as safe and necessary.

### Half-done / not done

- Playwright E2E after `supabase db reset --local`: 8/14 fail. All failing tests use `login()` → `completeOnboarding()` → `useUpdateProfile` → profile update. The profile update fails with "Could not save your profile. Please try again." Root cause under investigation — likely `auth.uid()` not returning the correct value in RLS policy `profiles_update_self_safe` against a freshly reset database, or `supabase.auth.getUser()` returning null during the profile update mutation. Tests pass when run against a database that has been running (not freshly reset).
- Real-browser accessibility verification — NOT done. Requires Playwright to be fully green first, then manual keyboard checks.
- Password-recovery email verification — NOT done locally. Relies on hosted Supabase Auth SMTP; Mailpit not configured.
- Turnstile production configuration — NOT verified. `VITE_TURNSTILE_SITE_KEY` is empty locally; widget renders `null`.

### Key files in current state

- `e2e/helpers.ts` — shared Playwright helpers (test-user creation via service role, login with onboarding, logout, club creation, seeding)
- `e2e/admin.test.ts`, `auth.test.ts`, `clubs.test.ts`, `events.test.ts`, `finance.test.ts` — all 14 tests passing against running DB
- `supabase/migrations/20261129000000_grant_table_privileges_to_authenticated.sql` — grants DML to `authenticated`, SELECT to `anon` (except `admin_allowlist`/`rate_limits`)
- `supabase/migrations/20261129000200_restore_profiles_anon_denial_and_grant_view_select.sql` — revokes anon SELECT on `profiles`; grants SELECT on views to `authenticated`
- `supabase/migrations/20261129000300_grant_service_role_app_table_privileges.sql` — grants DML to `service_role` on all tables
- `supabase/migrations/20261129000400_fix_profiles_rls_infinite_recursion.sql` — fixes profiles RLS infinite recursion via trigger

## KEY DECISIONS (do not re-litigate)

- **Table-level privileges are a prerequisite for RLS.** PostgreSQL evaluates table privileges before RLS policies, so without grants every table operation fails 42501 before RLS can run. RLS policies themselves were NOT modified.
- **`admin_allowlist` and `rate_limits` excluded** from all grants to `anon`/`authenticated` — developer-managed and locked respectively.
- **`service_role` gets DML on all tables** — standard Supabase posture; service_role bypasses RLS but still needs table-level privileges.
- **Profiles RLS infinite recursion fix** moved immutable-field checks (`account_type`, `school_id`, `email`) from the `profiles_update_self_safe` policy `WITH CHECK` clause (which self-joined `profiles` and caused 42P17) to a `BEFORE UPDATE` trigger `profiles_guard_immutable_fields`. Superuser/postgres exempted.
- **`useClubContext` role_assignments query rewritten** — removed embedded `leadership_roles(permissions)` because PostgREST cannot embed when two FKs exist between `role_assignments` and `leadership_roles` (composite + simple). Now queries roles separately.
- **Post-sign-in routing gated by `clubset_next`** in sessionStorage — set by login page before sign-in, consumed exactly once by AuthProvider, prevents redirect loops on profile refetch that kicked users off club/event/finance pages back to `/`.
- **`activationRpcCalled` ref** prevents `activate_administrator()` RPC from firing more than once per page load (page.goto() remounts AuthProvider, resetting refs).
- **Test users created via Supabase Admin API (service role)** with `email_confirm: true` — local Auth requires email confirmation and no SMTP is configured.
- **Playwright on `http://localhost:8080`** (the app's actual Vite dev port), Chromium only, `reuseExistingServer: true`, dev dependency only.
- **`.env` is gitignored** and contains local Supabase credentials + service-role key. Never read/print/commit it.

## FILES CHANGED

| File | Action | What it does |
|------|--------|--------------|
| `src/lib/auth/context.tsx` | Modified | Fixed post-sign-in routing: `postSignInRouted` ref prevents redirect loops; `activationRpcCalled` ref prevents double `activate_administrator()` RPC; `clubset_next` consumed exactly once |
| `src/routes/login.tsx` | Modified | Sets `clubset_next = "/"` in `handleStudentLogin` before sign-in so AuthProvider routes user to home |
| `src/lib/hooks/use-club.ts` | Modified | Rewrote `role_assignments` query: removed embedded `leadership_roles(permissions)`; now queries `leadership_roles` separately after getting `role_id`s |
| `src/routes/clubs/new.tsx` | Modified | Added `value={option.value}` to radio inputs so Playwright `getByRole("radio")` can find them |
| `e2e/helpers.ts` | Modified | Seeded leaders now get `onboarding_complete = true` so they land on club pages instead of `/onboarding` |
| `supabase/migrations/20261129000000_grant_table_privileges_to_authenticated.sql` | New (prior session) | Grants DML to `authenticated`, SELECT to `anon` on all app tables except `admin_allowlist`/`rate_limits` |
| `supabase/migrations/20261129000200_restore_profiles_anon_denial_and_grant_view_select.sql` | New (prior session) | Revokes anon SELECT on `profiles`; grants SELECT on `club_finances` + `finalized_attendance` views to `authenticated` |
| `supabase/migrations/20261129000300_grant_service_role_app_table_privileges.sql` | New (prior session) | Grants SELECT/INSERT/UPDATE/DELETE to `service_role` on all tables |
| `supabase/migrations/20261129000400_fix_profiles_rls_infinite_recursion.sql` | Modified (this session) | Fixed superuser exemption check (`current_user = 'postgres' or rolsuper`) |
| `e2e/admin.test.ts` | New | Admin neutrality (no email oracle) + admin route protection |
| `e2e/auth.test.ts` | New | Login, logout, protected-route redirect, forgot-password, reset-password, Turnstile-not-configured |
| `e2e/clubs.test.ts` | New | Student club creation + three distinct verifications + cross-club isolation |
| `e2e/events.test.ts` | New | Leader creates event + cross-club event isolation |
| `e2e/finance.test.ts` | New | Leader records expense + cross-club finance isolation |
| `playwright.config.ts` | New | Playwright config: Chromium, baseURL localhost:8080, dev server reuse |
| `package.json` / `package-lock.json` | Modified | Added `@playwright/test` dev dependency |
| `HANDOFF.md` | Modified | This file |
| `supabase/tests/transaction_void.sql` | Modified (prior session) | pgTAP test bug fixes: `count(*)::integer`, `'income'::public.transaction_type`, plan count 11→10 |

## WHAT DIDN'T WORK (do not try these again)

- `supabase config.toml` `[auth] email_autoconfirm = true` — invalid key; `supabase stop` failed to parse. Reverted. Instead: create confirmed users via service-role Admin API.
- Playwright `webServer` mode conflicts with manually-started dev server — set `reuseExistingServer: true` and start `npm run dev` manually first.
- Playwright `page.fill('input[id="club-name"]')` times out after login — app redirects to `/onboarding` for new profiles; need onboarding handling before navigating to `/clubs/new`.
- Playwright `button:has-text("Continue")` matches both Google button and email submit button — need `button[type="submit"]:has-text("Continue")` for the email form.
- Mailpit API returns no emails — local SMTP not configured; use service-role Admin API to confirm emails instead.
- `supabase test db` previously failed 8/10 files with `42501` — resolved by the table-privilege migration.
- PostgREST embedded select `leadership_roles(permissions)` from `role_assignments` — fails with "more than one relationship was found" because two FKs exist; query roles separately instead.
- `pg_has_role(current_user, 'superuser')` — invalid; 'superuser' is not a grantable privilege. Use `current_user = 'postgres' or exists (select 1 from pg_authid where rolname = current_user and rolsuper)`.
- `pg_has_role(current_user, 'superuser')` → column `usesuper` does not exist; correct column is `rolsuper`.

## GOTCHAS

- `.env` exists at project root with Supabase credentials + service-role key (gitignored via `.gitignore` `.env*`). Never read, print, copy, or commit it.
- `.agents/handoff/` is gitignored via `.gitignore` — handoff files won't show in `git status`.
- `npm run lint` baseline is 14,910 errors / 14 warnings (pre-existing CRLF + single-quote in untouched files). Do not repository-wide reformat.
- `npm run typecheck` must pass before commit; `npm run build` must pass before commit.
- Mail delivery for password-reset emails relies on hosted Supabase Auth SMTP — not tested anywhere.
- Local Supabase stack must be running before E2E tests: `supabase status` to verify, `supabase db reset` to refresh, then `npm run dev` on port 8080, then `npx playwright test`.
- `supabase config.toml` is tracked in git — do not modify it (invalid keys break `supabase stop`).
- Do not reset/clean/stash/discard user work; `.env` must never be exposed.
- WSL/Ubuntu has Docker distro but Docker CLI not available inside WSL — work from Windows PowerShell where Docker CLI works.
- **After `supabase db reset --local`, E2E tests fail** on profile update during onboarding until the database has been running for a while. This is a known open issue under investigation.
- `auth.uid()` returns empty string when `request.jwt.claims` is not set correctly in a raw `set role authenticated` session; the app's Supabase client sets it properly via JWT.

## NEXT STEPS (in order)

### Task 1: Fix Playwright E2E profile update failure after `supabase db reset --local`

**What:** All 8 failing tests use `login()` → `completeOnboarding()` → profile update. Investigate why `useUpdateProfile` mutation fails with "Could not save your profile. Please try again." on a freshly reset database.

**Where:** `e2e/helpers.ts` (`login`, `completeOnboarding`), `src/lib/queries.ts` (`useUpdateProfile`), `src/lib/auth/context.tsx` (post-sign-in routing), `supabase/migrations/20261129000400` (profiles RLS policies/trigger).

**Acceptance criteria:** `npx playwright test` → all 14 tests pass consistently, including immediately after `supabase db reset --local`.

### Task 2: Complete real-browser accessibility verification

**What:** Using the now-green Playwright Chromium browser, perform manual keyboard checks:
- Skip-to-main link activates on first Tab (target `#main-content` already fixed in `app-shell.tsx`)
- Notification bell reachable, keyboard-operable, announces unread count
- Dialog/sheet open/close, focus management, focus restoration
- Form labels, validation, status/error announcements (`role="status"`/`role="alert"`)
- Visible focus indicators at multiple viewports
- Mobile navigation and overlays at narrow viewports
- Light and dark themes render correctly
- `prefers-reduced-motion` disables animations
- Truncated names have accessible alternatives
- Touch target sizes reasonable

**Where:** Manual checks in the Playwright Chromium browser at `http://localhost:8080`. No new dependencies (no axe/scanner unless concretely justified).

**Acceptance criteria:** Documented checklist of what passed/failed in `.agents/handoff/`; no claim of WCAG conformance beyond what was actually tested.

### Task 3: Document email and Turnstile configuration gaps; run final definition of done; produce M6 completion determination

**What:**
- Confirm local password-recovery email is generated (check Mailpit or Supabase Auth logs); document that production SMTP is unverified
- Document Turnstile behavior: `VITE_TURNSTILE_SITE_KEY` empty → widget returns `null`, forms submit without captcha; production requires setting `VITE_TURNSTILE_SITE_KEY` in hosted project
- Run fresh definition of done: `npm run typecheck`, `npm run test`, `npm run build`, `npm run check:sql`, `npm run lint` (compare to baseline), full pgTAP suite, full Playwright suite
- Write final M6 handoff report under `.agents/handoff/` with one clear determination: M6 complete, or M6 incomplete with exact remaining requirements

**Where:** `.env` (read-only, never print), Mailpit local SMTP, hosted Supabase project (hibernated, unverifiable), `.agents/handoff/`.

**Acceptance criteria:** All checks pass or remaining failures explicitly documented; final handoff report contains all 11 required sections with one clear M6 complete/incomplete determination.

---

**Confirmation:** Nothing was committed, pushed, deployed, or applied to hosted production. All work is local and uncommitted on `main`. `.env` contains local credentials and is gitignored — never read, printed, or committed.