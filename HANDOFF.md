# Clubset Handoff

## GOAL

Complete Clubset Phase 3 (public password recovery and financial exports / transaction correction) so students can recover forgotten passwords and club leaders can audit-correct financial transactions without destroying history. The changes are local implementation only — nothing is committed, pushed, or deployed.

## CURRENT STATE

### Done and working (verified)

**M3 Milestone 2 — Public password recovery** (from prior session):
- `src/routes/forgot-password.tsx` — `/forgot-password` route: email input, Turnstile-protected, neutral confirmation (no account enumeration), calls `useForgotPassword()` → `supabase.auth.resetPasswordForEmail()`.
- `src/routes/reset-password.tsx` — `/reset-password?token_hash=xxx` route: new password + confirmation, Turnstile-protected, calls `useResetPassword()` → `verifyOtp({ type: 'recovery' })` → `updateUser({ password })`, auto-redirects to `/login` on success.
- `src/lib/queries.ts` — Added `useForgotPassword()` and `useResetPassword()` hooks.
- `src/routes/login.tsx` — Added "Forgot password?" link below the student password field.
- `src/routeTree.gen.ts` — Added route tree entries for both new routes.
- `src/lib/queries.test.ts` — 10 new tests for the recovery hooks.
- Verified: `npm run test` (157 tests pass), `npm run typecheck` (exit 0), `npm run build` (exit 0), `npm run lint` (no new errors).

**M3 Milestone 3 — Financial exports & transaction correction** (current session):
- `supabase/migrations/20261128000001_void_transaction.sql` — New migration adding `voided_at`, `voided_by`, `void_reason` columns to `public.transactions` and `public.void_transaction(target_tx, reason)` RPC.
- `src/lib/finance/csv-export.ts` — `transactionsToCsv()` and `duesToCsv()` pure functions using existing `csvEscape()` for RFC 4180 + formula-injection protection.
- `src/lib/finance/csv-export.test.ts` — 11 CSV export tests.
- `src/lib/types/database.ts` — Added `voided_at`, `voided_by`, `void_reason` to `TransactionRow`.
- `src/lib/queries.ts` — Added `useVoidTransaction()` hook calling `void_transaction()` RPC.
- `src/routes/clubs/$clubId/finance.tsx` — CSV export buttons (permission-gated), void buttons per expense row (permission-gated), void confirmation dialog, voided rows shown faded with "Voided" badge.
- `supabase/tests/transaction_void.sql` — pgTAP authorization tests (11 tests) — NOT runnable locally due to pre-existing `authenticated` role table-grant issue.
- Verified `void_transaction()` directly via Docker/psql against local Supabase stack: all 9 functional checks pass (void, offset creation, balance neutrality, duplicate prevention, empty-reason rejection, member 42501 denial, audit records, original record preservation).
- Verified: `npm run test` (168 tests pass), `npm run typecheck` (exit 0), `npm run build` (exit 0), `npm run check:sql` (59/59 SQL files parse cleanly), `npm run lint` (no new errors).

### Not done / half-done

- `transaction_void.sql` pgTAP test file exists but cannot run locally due to pre-existing `authenticated` role missing table-level SELECT/INSERT grants on `transactions`, `club_verifications`, `data_table_rows`, `dues`, `form_responses`, `rsvps` (affects ALL pre-existing pgTAP files, not just this one).
- No E2E/browser tests for the recovery flow or void/export UI.
- CSV export uses client-side fetched data (limits: 100 transactions in funds, 200 in finance). Larger datasets need server-side export.
- Void buttons only in finance Expense Ledger, not funds.tsx Overview tab.
- Email delivery for password-reset emails not tested in any environment (relies on hosted Supabase Auth SMTP config).

### Git status

Branch: `main`, HEAD `5bf051b` ("M1"), upstream `origin/main` in sync.
Working tree has 6 modified files + 6 new untracked files. Nothing committed, pushed, or deployed.
`.env` exists at project root containing `SUPABASE_ACCESS_TOKEN` (gitignored, not tracked).

## KEY DECISIONS (do not re-litigate)

| Decision | Rationale |
|----------|-----------|
| **Reversal/adjustment void model** (mark voided + create offsetting transaction) instead of destructive delete | Preserves audit history while keeping `club_finances` balance accurate. Matches existing `add_transaction()` + `mark_dues_paid()` audit pattern via `private.record_audit()`. |
| **No new permissions** | Reuses existing `manage_finances` permission already held by Treasurer role and administrators. RLS `transactions_update_leader` policy already covers UPDATE of void columns. |
| **SECURITY INVOKER for `void_transaction()`** | Authorization re-checked server-side; never by UI alone. Matches `add_transaction()` pattern. |
| **CSV exports as pure functions** | `transactionsToCsv()` / `duesToCsv()` format already-fetched data; authorization/club-scoping enforced by RLS on the queries that fetch the data, not in the CSV functions. |
| **Existing `csvEscape()` utility reused** | Provides RFC 4180 escaping + formula-injection protection (leading `=+-@` tab-prefixed). No new dependency. |
| **Manual `routeTree.gen.ts` edits** | TanStack Router code generator not run; entries manually added matching existing file format. |

## FILES CHANGED

| File | Action | Purpose |
|------|--------|---------|
| `src/lib/queries.ts` | Modified | Added `useForgotPassword()`, `useResetPassword()`, `useVoidTransaction()` hooks |
| `src/lib/queries.test.ts` | Modified | +10 tests for recovery hooks (from M2), now 157 total tests |
| `src/lib/types/database.ts` | Modified | Added `voided_at`, `voided_by`, `void_reason` to `TransactionRow` type |
| `src/routeTree.gen.ts` | Modified | Added route tree entries for `/forgot-password` and `/reset-password` |
| `src/routes/login.tsx` | Modified | Added "Forgot password?" link below student password field |
| `src/routes/clubs/$clubId/finance.tsx` | Modified | CSV export buttons, void buttons, void confirmation dialog, voided-row styling |
| `src/lib/finance/csv-export.ts` | New | `transactionsToCsv()`, `duesToCsv()` CSV formatting utilities |
| `src/lib/finance/csv-export.test.ts` | New | 11 tests for CSV exports (escaping, formula injection, voided status, etc.) |
| `src/routes/forgot-password.tsx` | New | `/forgot-password` route component |
| `src/routes/reset-password.tsx` | New | `/reset-password?token_hash=xxx` route component |
| `supabase/migrations/20261128000001_void_transaction.sql` | New | Adds void columns + `void_transaction()` RPC |
| `supabase/tests/transaction_void.sql` | New | pgTAP authorization tests (11 tests) |

## WHAT DIDN'T WORK (do not retry)

| Approach | Why it failed | Fix applied |
|----------|---------------|-------------|
| `UPDATE ... RETURNING *` without `INTO` in PL/pgSQL | "query has no destination for result data" error | Removed `RETURNING *`; data already fetched via earlier `SELECT INTO` |
| `CASE WHEN ... THEN 'expense' ELSE 'income' END` returning `text` into `transaction_type` enum column | `column "type" is of type transaction_type but expression is of type text` | Added `::public.transaction_type` cast |
| `RETURN (SELECT * FROM ...)` for composite return type | "subquery must return only one column" error | Changed to `SELECT * INTO result; RETURN result;` |
| pgTAP `transaction_void.sql` running via `supabase test db` | `42501: permission denied for table transactions` — `authenticated` role lacks table-level grants; affects ALL pre-existing pgTAP files too | Verified `void_transaction()` directly via `docker exec psql -f` against local stack instead (all 9 checks pass) |
| Running multiple SQL statements via `supabase db query` CLI | "cannot insert multiple commands into a prepared statement" | Split into individual queries or used `docker exec psql -f` |

## GOTCHAS

1. **`SUPABASE_ACCESS_TOKEN` and `SUPABASE_DB_PASSWORD`** are set as environment variables (User scope) for Supabase CLI. They are NOT in `.env` (`.env` is gitignored). To run `supabase` CLI commands against hosted, set `SUPABASE_ACCESS_TOKEN`; to run `supabase db push --linked` or `migration up --linked`, set `SUPABASE_DB_PASSWORD` as well.

2. **`supabase test db` fails on ALL pgTAP files** with `42501: permission denied` — this is a pre-existing environment issue, not caused by our changes. The `authenticated` role lacks table-level INSERT/SELECT grants. Do not attempt to "fix" by granting table privileges; that would change the security model.

3. **`supabase db reset --local` recreates the entire local database** — use it before running pgTAP tests to ensure all migrations (including `20261128000001_void_transaction.sql`) are applied.

4. **`supabase migration up --linked` / `db push --linked` require `SUPABASE_DB_PASSWORD`** — the access token alone is insufficient for write operations against hosted.

5. **JWT claims in psql** — when testing RPCs via psql, use `SELECT set_config('request.jwt.claims', '{"sub":"..."}', false)` with `is_local=false` so claims persist across statements in the same session.

6. **Turnstile CAPTCHA** requires `VITE_TURNSTILE_SITE_KEY` to be configured; without it, the widget returns null and forms cannot be submitted (by design).

7. **Route tree** — `src/routeTree.gen.ts` was manually edited, not regenerated by the TanStack Router code generator. If the generator is run later, it will overwrite these manual entries.

8. **`.env` at project root** — contains `SUPABASE_ACCESS_TOKEN`. Gitignored via `.gitignore` (lines 20-21 and 69). Do not commit.

## NEXT STEPS

### Task 1: Run pgTAP tests against local Supabase stack
**Acceptance criteria:** `supabase db reset --local` succeeds, then `supabase test db` shows `transaction_void.sql` passing (or at minimum confirms the same pre-existing `permission denied` failures that affect all other pgTAP files — proving our test is not uniquely broken).

**Commands:**
```
supabase db reset --local
supabase test db
```
**Note:** Expect pre-existing failures in `club_lifecycle.sql`, `dues_lifecycle.sql`, etc. Verify `transaction_void.sql` fails only with the same `permission denied` pattern (not syntax errors).

### Task 2: Browser/E2E verification of recovery flow and void UI
**Acceptance criteria:** A signed-out user can reach `/forgot-password`, submit an email, and see the neutral confirmation; a recovery-link user can reach `/reset-password?token_hash=...`, set a new password, and be redirected to `/login`; a club leader with `manage_finances` can void an expense and see the offsetting transaction and "Voided" badge.

**Method:** Manual browser verification against `https://clubset.vercel.app` (reachable per M2 handoff) or local dev server (`npm run dev`). Email delivery depends on hosted Supabase Auth SMTP config — confirm separately.

### Task 3: Commit and push (requires explicit user authorization)
**Acceptance criteria:** All changes staged and committed to `main`; no secrets in commit; `HANDOFF.md` included.

**Files to commit:**
- `src/lib/queries.ts`, `src/lib/queries.test.ts`
- `src/lib/types/database.ts`, `src/lib/finance/csv-export.ts`, `src/lib/finance/csv-export.test.ts`
- `src/routes/login.tsx`, `src/routes/clubs/$clubId/finance.tsx`
- `src/routes/forgot-password.tsx`, `src/routes/reset-password.tsx`
- `src/routeTree.gen.ts`
- `supabase/migrations/20261128000001_void_transaction.sql`
- `supabase/tests/transaction_void.sql`
- `HANDOFF.md`

**Do NOT commit:** `.env` (gitignored), `.output/` build artifacts, `.wrangler/` deploy config.

**Before committing:** Run `npm run test`, `npm run typecheck`, `npm run build`, `npm run check:sql`, `npm run lint` one final time.