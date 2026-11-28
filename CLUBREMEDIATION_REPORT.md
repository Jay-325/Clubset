# Clubset — Remediation Report (Phase 1/2 Closeout)

**Repository:** C:\Users\Arinjay\Desktop\Clubset  
**Branch:** `main` | **HEAD:** `ca6d09b` "Notification button fixes/change"  
**Upstream:** `origin/main` (in sync: 0 ahead, 0 behind)  
**Working tree:** changes present, nothing committed/pushed/deployed  
**Date:** 2026-11-28  
**Authorization:** No commit, push, deploy, hosted migration, production data change, or credential rotation was performed.

---

## 1. Root cause of the build regression

The regression was introduced in HEAD commit `ca6d09b` ("Notification button fixes/change"). That commit rewrote the notifications button in `src/components/app-shell.tsx` but left the file in a broken state:

1. **Duplicated, orphaned JSX fragment** (approx. lines 257–279 of the original): a second `Tooltip`/`TooltipTrigger`/`TooltipContent` close sequence that was never opened, producing JSX parse errors.
2. **Invalid JSX inside the surviving `Tooltip`**: `{unreadCount > 0 ? ({unreadCount} unread) : ("No new notifications")}` — an expression followed by raw text inside a parenthesized ternary branch is not valid JavaScript/JSX.
3. **Broken imports / usage**: removed `Link` and `useLocation` from the `@tanstack/react-router` import while both are still used; added `Tooltip` but not `TooltipTrigger`/`TooltipContent`; added a duplicate `useUnreadNotificationCount` import and an unused `useMarkNotificationRead` import; used `router.push(...)` which does not exist on TanStack Router's `useRouter` (should be `router.navigate`).

Result at HEAD: `npm run typecheck`, `npm run build`, and 3 vitest suites (`app-routing`, `email-link-landing`, `login-captcha`) all failed. The prior commit `e5583b5` ("no receipts") built cleanly.

---

## 2. Findings — status of each Priority 1/2 item

### Priority 1 — Restore the build: FIXED

| Check | Before (HEAD) | After | Evidence |
|-------|---------------|-------|----------|
| `npm run typecheck` | FAIL (10+ errors in app-shell.tsx) | PASS | exit 0 |
| `npm run build` | FAIL (parse error app-shell.tsx:240:37) | PASS | exit 0, bundle produced |
| `npm run test` | 129 pass; 3 suites fail to transform | 147 pass (16 files) | exit 0 |
| `npm run check:sql` | PASS (57 files) | PASS (58 files) | exit 0 |

The 3 previously-failing test suites now pass; total rose from 129 to 147 (14 new `csvEscape` unit tests).

### Priority 2.A — Club verification enforcement (`review_club()`): FIXED (database), TESTS NOT RUNNABLE LOCALLY

**The bypass was real.** `review_club()` (SECURITY DEFINER) approved a club after checking only administrator access and founder-is-student; it never checked `student_verification_count(target_club) >= 3`. The `guard_club_status_change()` trigger also lets administrators (and `current_user = 'postgres'`, the SECURITY DEFINER owner) through, so it did not backstop approval.

**Fix:** New forward-only migration `supabase/migrations/20261128000000_enforce_club_approval_verification_threshold.sql` recreates `review_club()` adding `if public.student_verification_count(target_club) < 3 then raise exception ... errcode = '23514'` right after the founder-student check, before provisioning. Administrator authorization, SECURITY DEFINER, `set search_path = public`, grants, and fail-closed behavior are all preserved. Nothing is weakened.

**Tests:** pgTAP tests added to `supabase/tests/club_lifecycle.sql` (plan 33 → 37): existing approval test now sets up 3 verifications for Robotics Club before approving; new section J proves approval of a club with only 1 verification fails with `23514` and leaves the club unpromoted. `check:sql` parses all 58 SQL files cleanly. **pgTAP itself cannot run here** (no local Postgres stack / Docker daemon confirmed / `psql` absent), so these tests are written but not executed.

### Priority 2.B — Conditional React hooks (`settings.tsx`): FIXED

`useClubAccess`, three `useState`, one `useEffect`, and `useMutation` were called after early-return guards (`context.isLoading`, `!club`, `!mayManage`), a Rules of Hooks violation. **Fix:** moved all hooks above every early return (pure reordering, no logic change). `useClubAccess` is safe to call unconditionally (returns safe defaults when not loaded).

Verified: `tsc --noEmit` exit 0; `eslint` react-hooks/rules-of-hooks error resolved (only two pre-existing `prettier/prettier` formatting notes remain in untouched sections — left alone per the no-unrelated-reformat rule).

### Priority 2.C — CSV formula-injection handling (`csvEscape`): FIXED

`csvEscape` checked `/^[=+\-@\t]/` against the raw first character, so leading whitespace/control characters (e.g. ` =1+2`) bypassed the formula-injection flag. **Fix:** extracted the single shared implementation to `src/lib/csv.ts` and strips leading whitespace/control characters before testing the prefix (`value.replace(/^[\s\uFEFF\x00-\x1F]+/, "")`), then tab-prefixes dangerous values as before. RFC 4180 quoting unchanged.

Added `src/lib/csv.test.ts` with 14 tests: ordinary value, comma, quotes, newline, carriage return, formula prefixes `= + - @`, leading whitespace before formula, leading spaces/tab before formula, leading control char before formula, leading whitespace on normal value (preserved unquoted), empty string. All pass; forms.tsx now imports the shared helper (no duplicate implementation).

### Receipt-management cleanup: already safe (not a Phase 3 deliverable)

Committed (`e5583b5`), pushed, in sync with origin. No receipt code/UI remains in `src/`; the forward-only migration `20261121000002_remove_receipt_management.sql` drops only the unused `receipt_path` column (no row carried a value), the `receipt_path` parameter on `add_transaction()`, and three receipt storage policies — no bucket or objects deleted. Financial transactions, dues, balances, permissions, audit logging intact and gated by `manage_finances`. **Not a Phase 3 deliverable unless the product decision changes.**

---

## 3. Exact files changed and why

| File | Change | Why |
|------|--------|-----|
| `src/components/app-shell.tsx` | Removed orphaned duplicate Tooltip fragment; fixed invalid ternary JSX → template literal; restored `Link`/`useLocation` imports; added `TooltipTrigger`/`TooltipContent`; removed duplicate/unused imports; `router.push` → `router.navigate` | Repair the `ca6d09b` build regression; keep notification behavior intact |
| `src/routes/clubs/$clubId/settings.tsx` | Moved `useState`×3, `useClubAccess`, `useEffect`, `useMutation` above all early returns | Fix Rules of Hooks violation |
| `src/routes/clubs/$clubId/forms.tsx` | Removed local `csvEscape`; import shared `csvEscape` from `@/lib/csv` | Single shared implementation, testable |
| `src/lib/csv.ts` (new) | Shared `csvEscape` with leading-whitespace/control-character stripping before formula-prefix check | Fix formula-injection bypass; reusable |
| `src/lib/csv.test.ts` (new) | 14 unit tests for csvEscape | Prove the fix |
| `supabase/migrations/20261128000000_enforce_club_approval_verification_threshold.sql` (new) | `review_club()` requires `student_verification_count(target_club) >= 3` before approving | Close administrator bypass of the three-verification rule |
| `supabase/tests/club_lifecycle.sql` | Robotics Club now gets 3 verifications before approval; new section J (approval fails below 3); plan 33→37 | pgTAP coverage of the threshold |
| `CODEMAP.md` | Regenerated: accurate migration list (both receipt-removal and new migration), accurate file paths, finance.tsx listed, test files listed | F-04 accuracy; no invented files, no PII quoted |

**Lines changed (tracked source):** app-shell.tsx −33 net, forms.tsx −21 net, settings.tsx pure reorder (75 insertions / 69 deletions, moved blocks). New files: `csv.ts`, `csv.test.ts`, the migration.

---

## 4. Migrations added

`supabase/migrations/20261128000000_enforce_club_approval_verification_threshold.sql` (forward-only, new untracked file): recreates `public.review_club(uuid, boolean, text)` SECURITY DEFINER with `set search_path = public`, keeping the administrator check and founder-is-student check, and adding a fail-closed `student_verification_count(target_club) >= 3` gate before a club may enter `approved`. Comment documents purpose and rollback (recreate from `20261117000100`). Parses cleanly via `check:sql`.

No already-applied migration was edited. No receipt functionality reintroduced.

---

## 5. Skills invoked

`using-superpowers`, `git-digest`, `ponytail`, `systematic-debugging`, `supabase`, `supabase-postgres-best-practices`, `test-driven-development`, `verification-before-completion`, `ponytail-review`, `codemap`.

---

## 6. Tests run and actual results (fresh, at HEAD `ca6d09b` + changes)

| Command | Result | Details |
|---------|--------|---------|
| `npm run typecheck` | PASS | exit 0 (`tsc --noEmit`) |
| `npm run build` | PASS | exit 0, client + SSR bundles produced |
| `npm run test` | PASS | 16 files, 147 tests pass, exit 0 (was 129 pass + 3 failing suites at broken HEAD) |
| `npm run check:sql` | PASS | 58 SQL files parse cleanly, exit 0 |
| `npm run lint` (changed files) | app-shell.tsx clean; settings.tsx only 2 pre-existing `prettier/prettier` notes in untouched sections | no new lint classes introduced |

---

## 7. Tests NOT run and reasons

| Test | Reason |
|------|--------|
| pgTAP (`supabase test db` / `club_lifecycle.sql`) | No local Postgres stack; Docker daemon not confirmed; `psql` absent. Cannot connect to hosted Supabase either (MCP server not connected; project previously hibernated). Tests written but not executed — do not claim they passed. |
| Browser / E2E | vitest runs in jsdom only; no browser-test tooling configured. No evidence a real end-user flow works end-to-end. |
| Hosted production read-only checks (migration state, RLS/grants, storage, anon `200` vs `42501`) | Supabase MCP server not connected; cannot inspect project `omcddzmtjqhrsxdxiewn`. |

---

## 8. Production verification (read-only)

- **Vercel (`https://clubset.vercel.app`):** reachable — returns the app ("Clubset"). Deployment appears accessible.
- **Supabase (`omcddzmtjqhrsxdxiewn`):** NOT verifiable. MCP server not connected; project was previously hibernated. Cannot confirm hosted migration list, the `amount > 0` dues constraint, receipt-cleanup status, RLS/grants, storage, or anon read behavior. **No hosted SQL writes, migrations, or data changes attempted or authorized.** The dues data-check query (`SELECT count(*) FROM public.dues WHERE amount <= 0;`) was not run (not authorized, and no connection available).

---

## 9. Git branch, HEAD, final working-tree status

- Branch: `main` (only branch used; no switches, no worktrees)
- HEAD: `ca6d09b` (unchanged)
- Upstream `origin/main`: in sync (0 ahead / 0 behind)
- Working tree: modified `CODEMAP.md`, `app-shell.tsx`, `forms.tsx`, `settings.tsx`, `club_lifecycle.sql`; new untracked `csv.ts`, `csv.test.ts`, `20261128000000_enforce_club_approval_verification_threshold.sql`; plus the pre-existing untracked `CLUBAUDIT_PHASE1_2_CLOSEOUT_AND_PHASE3_ROADMAP.md` (preserved).
- Nothing committed, pushed, stashed, reset, or cleaned.

---

## 10. Remaining blockers before Phase 3 can proceed

1. **pgTAP tests not executed** — the `review_club()` verification-threshold fix and its pgTAP tests cannot be validated without a local Postgres stack or access to the hosted project. Confirm these pass against a real database before relying on the fix.
2. **Hosted production state unconfirmed** — once Supabase wakes from hibernation (or MCP connects), read-only verification of migration state, RLS/grants, the `amount > 0` constraint, and anon read behavior is still owed. Do not apply migrations or change production config.
3. **No E2E/browser tests** — no evidence a real user completes signup → join club → RSVP → attend end-to-end. This is a Phase 3 Milestone 6 item, not a blocker for the current remediation, but should be addressed before any pilot.

Nothing in this report declares Phase 1 or Phase 2 complete. The application now compiles, builds, and tests cleanly, which is the prerequisite for Phase 3; the database-level verification fix and its tests still need a real Postgres run to be proven.
