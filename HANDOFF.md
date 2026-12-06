# Clubset Handoff

## GOAL

Complete Clubset Phase 3 verification: prove the local application functions correctly, core user workflows work, security/database protections are effective in practice, and Phase 3 is genuinely complete. Isolate remaining manual gates before a responsible 5–10-user school pilot. This is a **testing-and-audit task, not a development task** — no feature development, no source changes unless a confirmed defect is found. A new Cloudflare rate-limiting security requirement has been added (see NEXT STEPS).

**Active workstream:** Attendance finalization defect fix (Task 1.3C) — confirmed defect, awaiting authorization before implementation. Attendance E2E suite fully green (Tasks 1.3F + 1.3H complete).

---

## CURRENT STATE

Branch `main`, HEAD `356ca5ed434c002a649a835849dd59b8a5c28b2f` ("commit commit"), upstream `origin/main` — 0 ahead, 0 behind, working tree:
- `M HANDOFF.md` (this session)
- `M e2e/attendance.test.ts` (Tasks 1.3F + 1.3H — test-only changes, tracked but uncommitted)
One GitHub Desktop stash on `Dev-Branch-Ray` preserved untouched (`stash@{0}`). Nothing committed beyond `356ca5e`, pushed, deployed, or applied to hosted production in this session.

### Committed work (Task 1.2 — complete)

- **Commit `356ca5e`** ("commit commit"): Task 1.3C changes already committed in HEAD — migration `supabase/migrations/20261206000000_remove_rsvp_auto_confirm_from_finalize.sql`, pgTAP test `supabase/tests/attendance_finalize.sql` corrected to `'rsvp_pending'`, E2E finalization assertion corrected. All verified via typecheck PASS, check:sql PASS, focused finalization test PASS.
- **Commit `873f105`**: `fix: resolve attendance roster profile relationship` — modified `src/lib/queries.ts` only (`useAttendanceForEvent()`).
  - Fixed PGRST201 by naming the `attendance_user_id_fkey` relationship explicitly: `profiles!attendance_user_id_fkey(id, full_name, grade, avatar_url)`.
  - Mapped PostgREST's plural `profiles` embed key to singular `profile` for component compatibility (`attendance.tsx:275` reads `row.profile`).
  - Preserved return type `Array<AttendanceRow & { profile: ProfileRow }>`, query key `["attendance", eventId]`, `enabled: Boolean(eventId)`, selected columns (`id, full_name, grade, avatar_url` only).
  - `npm run typecheck` — PASS.
- `e2e/attendance.test.ts` — 6 Playwright tests covering roster (leader sees RSVP records, veto UI, manual-add UI, non-leader read-only) + finalization (Test 5 asserts `rsvp_pending` after finalize-without-veto — reconciled with Task 1.3C fix).

### Tasks completed this session (read this first)

- **Task 1.3F — Manual attendance test fixture isolation** (`e2e/attendance.test.ts:151-202`): Made `full_name` unique per run (`Manual Test Student ${Date.now()}`), removed `.first()`, search + click by unique name, wrapped in `try`/`finally` with `serviceSupabase.auth.admin.deleteUser(student.id)` (cascades to profile + attendance via `ON DELETE CASCADE`) plus `deleteSeededClub`. Manual attendance test PASS on 3 consecutive runs.
- **Task 1.3G — Veto test root-cause investigation** (`e2e/attendance.test.ts:108-149`): Confirmed test synchronization defect — two buttons named "Veto RSVP" (roster button opens dialog at `attendance.tsx:306-314`; dialog confirm button at `attendance.tsx:362-369` calls `veto_rsvp()` → `correct_attendance()`). Test clicked `.first()` then `.last()` with no wait for React to mount dialog. Additionally `lctx.close()` cancelled the in-flight `veto.mutateAsync()` RPC before DB write completed (`handleVeto` at `attendance.tsx:203-208` awaits mutateAsync then closes dialog). Not a product code defect.
- **Task 1.3H — Veto test synchronization fix** (`e2e/attendance.test.ts:134-146`): Wait for dialog to mount (`toBeVisible`), scope confirm click to dialog locator (`dialog.getByRole("button", { name: /Veto RSVP/ })`), wait for dialog to close (`toBeHidden` — confirms RPC resolved before context closes). Veto test PASS on 4 consecutive runs. Full suite: **6/6 pass**.

### Done and working

- **`npm run typecheck`** — PASS (exit 0)
- **`npm run check:sql`** — PASS (all SQL files parse cleanly)
- **`npx playwright test e2e/attendance.test.ts`** — **6/6 PASS** against live local app on port 8080:
  - a leader sees RSVP records instead of 'Nobody has RSVPed'
  - a leader can veto an RSVP through the roster UI (was failing, now fixed)
  - a leader can add manual attendance through the roster UI (1.3F fix)
  - a non-leader member sees the read-only attendance experience
  - finalizing without veto leaves an unconfirmed RSVP as pending
  - a member without manage_attendance cannot finalize attendance
- **Historical: `npx playwright test`** — 14/14 PASS against live local app (admin, auth, clubs, events, finance tests) — run against prior environment state.
- **Runtime security against local DB** (verified via direct REST calls):
  - RLS enabled on all 40 public tables
  - anon → `profiles`: 42501; anon → `transactions`/`clubs`/`dues`/`events`/`memberships`: 200, 0 rows (RLS working)
  - anon → `admin_allowlist`: 42501 (deliberate exception, no client grants)
  - anon → `rate_limits`: 42501 (no client access)
  - `check_administrator_allowlist(candidate_email)` via anon RPC: returns boolean only, normalizes whitespace+case, malformed/empty input returns false, no PII disclosure

### Environment (verified working — Phase 0 gate)

| Item | Value |
|------|-------|
| Repository | Clubset (https://github.com/Jay-325/Clubset.git) |
| App URL | `http://localhost:8080` (Vite dev server, TanStack Start SSR) |
| Supabase API | `http://127.0.0.1:54321` — responding |
| Supabase DB | port 54322 — listening |
| Mailpit | port 54324 — listening |
| `.env` | gitignored, local `supabase-demo` keys, `VITE_TURNSTILE_SITE_KEY` empty (CAPTCHA off locally) |
| All keys | Local/demo issuer only — **zero production URLs**, no production writes possible |

### Blocked / cannot verify

- **`npm run test` (Vitest)** — BLOCKED: missing `@rolldown/binding-win32-x64-msvc` native binding on Windows. Cannot run `npm install` per restrictions.
- **`npm run build`** — BLOCKED: same missing rolldown binding.
- **pgTAP** — NOT RUNNABLE: WSL lacks `psql`, `pg_prove`, `node`; `~/.local/bin/supabase` does not exist; Docker CLI explicitly unsupported from WSL Ubuntu.
- **Cloudflare rate-limit inspection** — BLOCKED: Cloudflare MCP server not connected; `wrangler.jsonc` exists locally but no production Cloudflare access.
- **Supabase Auth SMTP/CAPTCHA config** — BLOCKED: no tool to inspect Auth dashboard config; `auth.instances` table empty locally.
- **Vercel production deployment** — BLOCKED: no Vercel tools; no `vercel.json`/`.vercel` directory locally.
- **Real-browser accessibility** — partially done via Playwright; full manual device checks not performed.

### Half-done / not done

- E2E tests fail immediately after `supabase db reset --local` on profile update during onboarding (known issue). Tests pass against a database that has been running.
- Production SMTP, CAPTCHA enforcement, Vercel deployment SHA, Cloudflare rate-limiting all unverified externally.
- Historical administrator PII in migration `20261103000000` line 41 — adult/school review needed.
- Attendance finalization defect (Task 1.3C): changes already committed in HEAD `356ca5e`; requires separate authorization before being considered fully closed per original task gate.
- Cloudflare rate-limiting security workstream not started (new explicit requirement).
- Missing e2e tests: password-recovery happy path + expired/reused token, financial void + duplicate void + offsetting + unauthorized operation + dues export scope.

---

## KEY DECISIONS (do not re-litigate)

- **Local Supabase stack is the test target** — all `.env` values point to `http://127.0.0.1:54321` with `supabase-demo` issuer keys. No production credentials anywhere.
- **Test users created via Supabase Admin API (service role)** with `email_confirm: true` — local Auth requires email confirmation and no SMTP is configured.
- **Playwright on `http://localhost:8080`** — Chromium only, `reuseExistingServer: true`, dev server started manually (`npm run dev`), Playwright `webServer` disabled/reuse mode (`playwright.config.ts:22-27`).
- **`.env` is gitignored** — contains local Supabase credentials + service-role key. Never read, print, copy, or commit it.
- **`has_club_permission`** takes `(uuid, public.club_permission)` enum, not `text` — grant naming wrong signature silently does nothing.
- **Attendance statuses** (`public.attendance_status` enum, `20260101000003:129-134`): `attended`, `did_not_attend`, `rsvp_pending`, `not_applicable`. No new status should be invented without examining schema constraints and downstream consumers.
- **Attendance finalization fix (Task 1.3C):** Remove the bulk `rsvp_pending → attended` UPDATE from `finalize_attendance()`. Event flag `attendance_finalized=true` still set. Unresolved RSVPs remain `rsvp_pending`. Vetoed rows protected by `status <> 'rsvp_pending'`. Forward-only migration; no table/column/policy/grant changes. `finalize_attendance()` stays SECURITY DEFINER with explicit `manage_attendance`/`is_club_admin` gate. Changes already committed in HEAD `356ca5e`; awaiting authorization for final sign-off.
- **Veto test synchronization fix (Task 1.3H):** Test-only fix — wait for dialog mount (`toBeVisible`), scope confirm click to dialog locator, wait for dialog close (`toBeHidden`) to confirm RPC completion before closing browser context. No `.last()` reliance, no arbitrary sleeps, no weakened assertions.
- **Cloudflare rate-limiting architecture** (proposed, not implemented): Layer 1 Cloudflare Worker endpoint at `clubset.vercel.app/api/admin-allowlist-check` (server-side rate limit by IP + SHA-256(normalized email), calls Supabase RPC via service_role); Layer 2 Cloudflare WAF rate-limit rule on that path; Layer 3 revoke `EXECUTE` on `check_administrator_allowlist(text)` from `anon`/`authenticated`. Requires explicit authorization before any grant change, deployment, or DNS/config change.
- **Test sequencing correction**: Playwright tests do **not** depend on Vitest/build. Playwright can run now against the existing live environment. Vitest/build are blocked separately by the missing rolldown binding.

---

## FILES CHANGED

| File | Action | What it does |
|------|--------|--------------|
| `src/lib/queries.ts` | Modified (committed `873f105`) | `useAttendanceForEvent()`: disambiguated `profiles` embed via `profiles!attendance_user_id_fkey`, mapped plural `profiles` key to singular `profile`. |
| `supabase/migrations/20261206000000_remove_rsvp_auto_confirm_from_finalize.sql` | Modified (committed `356ca5e`) | Task 1.3C migration — removes bulk `rsvp_pending → attended` UPDATE from `finalize_attendance()`. |
| `supabase/tests/attendance_finalize.sql` | Modified (committed `356ca5e`) | Task 1.3C pgTAP test — assertion corrected from `'attended'` to `'rsvp_pending'`. |
| `e2e/attendance.test.ts` | Modified (uncommitted) | Task 1.3F: manual attendance fixture isolation (unique name per run, try/finally cleanup with `deleteUser`). Task 1.3H: veto test synchronization fix (dialog mount wait, dialog-scoped confirm click, dialog close wait). All 6 tests present. |
| `HANDOFF.md` | Modified (this session) | This file — updated to reflect Tasks 1.2 + 1.3A + 1.3F + 1.3G + 1.3H state. |

**Not staged/committed:** `HANDOFF.md`, `e2e/attendance.test.ts`. `e2e/attendance.test.ts` must remain uncommitted and preserved.

Temp files created and deleted in prior sessions (not part of repo): `e2e/phase3-functional.spec.ts`, `e2e/accessibility.spec.ts`.

---

## WHAT DIDN'T WORK (do not try these again)

- Vitest/build on Windows — missing `@rolldown/binding-win32-x64-msvc` native binding. Do not attempt `npm install` (restricted). The dev server runs fine despite this; vitest/build are the only blocked commands.
- Veto test clicked `.first()` then `.last()` among two "Veto RSVP" buttons with no wait for React to mount the dialog — second click re-hit roster button, confirm RPC never fired (Task 1.3G root cause).
- Even after dialog-scoped confirm click, `lctx.close()` immediately after clicking cancelled the in-flight `veto.mutateAsync()` RPC before DB write — status stayed `rsvp_pending`. Fixed by waiting for dialog to close (`toBeHidden`).
- `download.path()` used without `await` in Playwright — it returns a Promise; must `await download.path()` before reading the file.
- `require("fs")` in Playwright test — `require` is not defined in ESM test files; use `import * as fs from "node:fs"` at top.
- `expect(locator).toHaveCount(greaterThanOrEqual(1))` — custom asymmetric matchers don't work with Playwright's `toHaveCount`; use `await locator.count()` then `expect(count).toBeGreaterThanOrEqual(1)`.
- RSVP button state check via `toHaveClass(/default/)` — button classes don't change in a simple way after RSVP; use a more direct assertion (e.g., toast message or database state).
- `pg_has_role(current_user, 'superuser')` — invalid; 'superuser' is not a grantable privilege, column is `rolsuper` not `usesuper`.
- Invoking Docker CLI from WSL Ubuntu — explicitly unsupported; use Windows PowerShell where Docker CLI works.
- Invoking `~/.local/bin/supabase` from WSL — does not exist.
- `npm run lint` baseline is pre-existing CRLF/single-quote errors in untouched files (lines 101, 168, 234 in `e2e/attendance.test.ts` are pre-existing baseline). Do not repository-wide reformat; do not introduce new lint classes.

---

## GOTCHAS

- `.env` exists at project root with Supabase credentials + service-role key (gitignored via `.gitignore` `.env*`). Never read, print, copy, or commit it.
- `.agents/handoff/` is gitignored via `.gitignore` — handoff files won't show in `git status`.
- `npm run typecheck` must pass; `npm run build` must pass (typecheck PASS, BLOCKED for build).
- Local Supabase stack must be running before E2E: ports 54321/54322/54324 must be listening, dev server on 8080, then `npx playwright test`.
- `supabase config.toml` is tracked — do not modify it (invalid keys break `supabase stop`).
- Do not reset/clean/stash/discard user work; `.env` must never be exposed.
- After `supabase db reset --local`, E2E tests fail on profile update during onboarding until DB has been running a while (known open issue).
- `check_administrator_allowlist()` RPC parameter is `candidate_email` (not `email`) — PostgREST 404 if wrong name.
- `download.path()` must be awaited in Playwright before `fs.readFileSync()`.
- Cloudflare rules on `clubset.vercel.app` do **not** automatically protect requests sent directly to the Supabase hostname. A Supabase custom domain alone does not eliminate access through the original Supabase hostname.
- `finalize_attendance()` defect is fixed in committed migration `20261206000000` but requires authorization for final sign-off (Task 1.3C).
- `useAdminLogin()` (`src/lib/queries.ts:86`) calls `check_administrator_allowlist()` RPC directly via Supabase client, not through any proxy. Rate limiting is client-side `enforceAuthRateLimit()` only.
- Task 1.2 committed diff uses `avatar_url` (not `avatar_key`) — confirmed at `src/lib/types/database.ts:88` and `src/lib/queries.ts:1010`.

---

## NEXT STEPS (in order, exact)

### Task 1.3C: Final sign-off on attendance finalization fix

**What:** The fix (removing bulk `rsvp_pending → attended` UPDATE from `finalize_attendance()`) is already committed in HEAD `356ca5e` via migration `20261206000000_remove_rsvp_auto_confirm_from_finalize.sql`, pgTAP `supabase/tests/attendance_finalize.sql` corrected to `'rsvp_pending'`, and E2E finalization assertion corrected. All verified via typecheck PASS, check:sql PASS, focused finalization test PASS.

**Acceptance criteria:**
- `finalize_attendance()` sets `events.attendance_finalized = true` for the event
- `finalize_attendance()` does NOT convert `rsvp_pending` rows to `attended`
- Vetoed rows (`did_not_attend`, `finalized_at` set) remain unchanged
- Manual attendance rows remain unchanged
- `attendance.finalized` audit entry still written
- Permission gate (`manage_attendance` or `is_club_admin`) unchanged
- No RLS, grant, or permission changes

**Requires:** Separate authorization before final sign-off. Do not proceed without it.

### Task 2: Unblock vitest and build, run full definition of done

**What:** Restore `@rolldown/binding-win32-x64-msvc` (via `npm install` when restrictions allow — `@rolldown` already pinned to 1.2.1 via override, no `package-lock.json` modification needed). Document Node/npm versions, lockfile state, dependency tree before installing. Do not modify `package.json`, `package-lock.json`, or unrelated dependencies. Do not mix Windows and WSL node_modules. Then run complete definition of done.

**Where:** Project root. Commands: `npm install`, `npm run typecheck`, `npm run test`, `npm run build`, `npm run check:sql`, `npm run lint`, `npx playwright test`.

**Acceptance criteria:**
- `npm run typecheck` — exit 0
- `npm run test` — all vitest tests pass (baseline 168/168)
- `npm run build` — exit 0, bundle sizes recorded and compared to baseline (index ~338 kB, client ~236 kB, styles ~81 kB)
- `npm run check:sql` — all 64 SQL files parse cleanly
- `npm run lint` — no new errors beyond pre-existing baseline
- `npx playwright test` — 14+/14 pass (including attendance/auth tests) against running local DB

### Task 3: Cloudflare rate-limiting security workstream (proposed)

**What:** Implement Cloudflare rate-limiting for `check_administrator_allowlist()` to prevent email enumeration. Layer 1: Cloudflare Worker endpoint at `clubset.vercel.app/api/admin-allowlist-check` (server-side rate limit by IP + SHA-256(normalized email), calls Supabase RPC via service_role). Layer 2: Cloudflare WAF rate-limit rule on that path. Layer 3: revoke `EXECUTE` on `check_administrator_allowlist(text)` from `anon`/`authenticated`.

**Where:** `wrangler.jsonc` (local config), Supabase grants (migration), possibly `src/routes/login.tsx` or admin page routing.

**Acceptance criteria:**
- Cloudflare Worker endpoint rate-limited by IP + SHA-256(normalized email)
- `check_administrator_allowlist()` returns one boolean only, no name/school/id
- `EXECUTE` revoked from `anon`/`authenticated` on `check_administrator_allowlist(text)` (policy predicates unaffected)
- No email-enumeration oracle exposed through the page (`useAdminLogin()` resolves identically for allowlisted and non-allowlisted addresses)
- Requires explicit authorization before any grant change, deployment, or DNS/config change

---

## Closure framework (three separate reports — do not conflate)

1. **Engineering implementation + local verification completion** — typecheck, vitest, Playwright, build, lint vs baseline, check:sql, all new e2e tests pass.
2. **Production-confirmed Phase 3 completion** — Vercel SHA, SMTP, CAPTCHA, rate limiting, smoke test (each VERIFIED PASS or explicitly BLOCKED).
3. **School pilot authorization** — PII review, governance sign-off, pilot approval (separate from technical closure).

Do not mark production gates or pgTAP as passed when blocked. Any exception requires explicit approval.

---

**Confirmation:** Task 1.2 committed as `873f105`. Task 1.3A investigation complete (read-only). Task 1.3C changes committed in `356ca5e` — awaiting authorization for final sign-off. Task 1.3F complete — manual attendance fixture isolation, test passes consistently. Task 1.3G complete — veto test root cause identified as test synchronization defect. Task 1.3H complete — veto test synchronization fix applied, full 6/6 attendance suite passes. `.env` contains local credentials and is gitignored — never read, printed, or committed. Cloudflare rate-limiting workstream is a proposal only; no implementation, deployment, grant change, or DNS/config change has been made.
