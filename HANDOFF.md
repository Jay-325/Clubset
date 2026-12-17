# Clubset Handoff

## GOAL

Complete Clubset Phase 3 security remediation: verify and harden 8 open security findings (FIND-01 through FIND-10, minus FIND-07/09/11 which are remediated/accepted) against the App Development Master Technical Standards. Prepare the application for a responsible 5–10 user school pilot by ensuring database-enforced security, passing all validation gates, and documenting remaining external dependencies.

## CURRENT STATE

**Branch:** `main` @ `526d3fa` ("test: improve E2E test data cleanup"), 5 commits ahead of `origin/main`

**Working tree:**
- **11 new migrations** (untracked): `20261213000001`–`000007` + `20261214000001`–`000003` + `20261215000001`–`000003` in `supabase/migrations/`
- **76 modified files** (mostly Impeccable skill sync artifacts in `.agents/`, `.claude/`, `.opencode/`)
- **3 tracked test file changes:** `src/lib/queries.test.ts` (type fix), `e2e/events.test.ts`, `src/lib/auth/oauth.ts`
- **1 stash** on `Dev-Branch-Ray` (`stash@{0}`) preserved

**Validation status (all passing locally):**
- `npm run check:sql` — 79/79 SQL files parse cleanly
- `npm run typecheck` — PASS
- `npm run build` — PASS
- `npx playwright test` — 33 passed / 1 skipped (password-recovery emailed link gap)
- `npm run lint` — 29,862 problems (baseline, no new errors)

**Database:** Local Supabase stack healthy (9/10 containers), all 79 migrations applied, 11 new migrations from this session active.

**8 Findings Status:**
| Finding | Priority | Status | Caveat |
|---------|----------|--------|--------|
| FIND-01 Membership identity | P1 | ✅ FIXED | No bypass test |
| FIND-02 Leadership requires membership | P1 | ✅ FIXED | No removed-leader test |
| FIND-03 Admin self-appointment | P1 | ✅ FIXED | `manage_settings` CANNOT appoint others; only `is_administrator()` can |
| FIND-04 Financial integrity | P1 | ✅ FIXED | Centralized audit trigger; DELETE blocked+audited; forge vectors revoked |
| FIND-05 Event/RSVP/Attendance | P1 | ✅ FIXED | No bypass test |
| FIND-06 Rate limiter | P1 | ✅ FIXED | No local concurrency test |
| FIND-08 Void offset | P1 | ✅ FIXED | No concurrency test |
| FIND-10 Dues idempotency | P1 | ✅ FIXED | No concurrency test |

**Test results:**
- pgTAP: 193/193 PASS (16 files, includes 6 new finding test files + 10 existing)
- Playwright E2E: 33 PASS, 1 SKIPPED (fixme: emailed recovery link)

**External blockers (unverified):**
- Staging Supabase project NOT provisioned
- Cloudflare API token NOT available
- SMTP/Resend + password recovery delivery NOT configured
- Turnstile/CAPTCHA enforcement NOT configured (empty site key locally)
- Cloudflare rate limiting NOT configured
- Vercel deployment SHA NOT verified
- Backup/restore NOT tested
- FERPA/COPPA review NOT scheduled
- Privacy Policy / Terms / Account Deletion / Data Export pages missing

## KEY DECISIONS

**Architecture:**
- TanStack Start + Supabase (PostgreSQL + Auth + Realtime)
- RLS as primary security boundary; all tables have RLS enabled
- `SECURITY DEFINER` functions for privileged operations; `SECURITY INVOKER` for user-scoped
- `private.record_audit` (non-exposed schema) for audit trail; `public.record_audit` revoked from `authenticated`
- `check_administrator_allowlist()` is the **only** anon-callable RPC; returns boolean only
- Administrator allowlist is developer-managed only; `admin_allowlist` table revoked from `anon`/`authenticated`
- `has_club_permission(uuid, club_permission)` takes enum, not text — grant naming wrong signature silently fails
- `force row level security` NOT enabled (table owners bypass RLS) — accepted risk M6

**Security patterns established:**
- Identity columns (`user_id`, `club_id`, `id`) immutable via triggers
- Leadership permissions require active membership (`status = 'active'`)
- Self-appointment to `club_administrators` blocked by policy + trigger
- Financial mutations guarded by BEFORE INSERT/UPDATE triggers
- Rate limiter uses stored `count` column (not `count(*)`)
- `void_transaction` / `mark_dues_paid` idempotent with guards
- **Centralized audit trigger on `transactions`** — every INSERT/UPDATE/DELETE writes audit via `private.record_audit`
- **Form publish trigger** — enforces question count ≥1, authorization, audit on status→published
- **Transaction delete guard** — blocks direct DELETE, allows cascade when club deleted, audits attempts

**Testing strategy:**
- pgTAP for database-level authorization (193 tests, all pass)
- Playwright E2E for UI + RPC happy paths (33 pass)
- Vitest for unit logic (189 pass, but Windows build blocked by `@rolldown/binding`)
- No CI/CD pipeline configured

**Naming conventions:**
- Migrations: `YYYYMMDDNNNNNN_description.sql` (forward-only, `create or replace`, `drop policy if exists`)
- Triggers: `<table>_<action>_<purpose>` (e.g., `memberships_guard_self_update`, `forms_validate_publish`, `transactions_block_delete`, `transactions_audit`)
- Functions: `snake_case` matching RPC names
- Policies: `<table>_<action>_<actor>` (e.g., `memberships_update_leader`)

## FILES CHANGED

### New Migrations (untracked, in `supabase/migrations/`)

| File | Finding | Purpose |
|------|---------|---------|
| `20261213000001_fix_membership_ownership_pin.sql` | FIND-01 | Extends `guard_membership_self_update` trigger to pin `user_id`/`club_id` for leader updates |
| `20261213000002_prevent_admin_self_appointment.sql` | FIND-03 | Tightens `club_admins_write` policy + `prevent_admin_self_appointment` trigger |
| `20261213000003_require_active_membership_for_leadership.sql` | FIND-02 | Adds active membership check to `is_club_leader()` and `has_club_permission()` |
| `20261213000004_financial_integrity_guards.sql` | FIND-04 | `validate_transaction_write` + `validate_dues_write` triggers; tightens `dues_write` policy |
| `20261213000005_event_rsvp_attendance_integrity.sql` | FIND-05 | Tightens `rsvps_insert_via_rpc`, `events_insert_leader`, `attendance_insert_leader` policies |
| `20261213000006_fix_rate_limiter_counter.sql` | FIND-06 | Fixes `check_rate_limit` to read stored `count` column |
| `20261213000007_void_dues_idempotency.sql` | FIND-08, FIND-10 | `void_transaction` double-void guard; `mark_dues_paid` idempotency |
| `20261214000001_fix_dues_payment_trigger.sql` | FIND-10 | GUC-based trigger guard (`clubset.mark_dues_paid_rpc`); SECURITY DEFINER `mark_dues_paid` with `transaction_id` restore |
| `20261214000002_fix_admin_authority.sql` | FIND-03 | Restrict `club_administrators` to `is_administrator()`; fix self-appointment trigger |
| `20261214000003_fix_financial_audit_integrity.sql` | FIND-04 | Centralized audit trigger; DELETE block+audit; revoke forge vectors; remove inline audit calls |
| `20261215000001_fix_attendance_form_audit_permissions.sql` | FIND-05, FIND-04 | `correct_attendance`, `veto_rsvp`, `publish_form` → SECURITY DEFINER; audit via trigger |
| `20261215000002_fix_transaction_cascade_delete.sql` | FIND-04 | `transactions_block_delete`: allow cascade when club deleted; block direct DELETE |
| `20261215000003_fix_form_publish_bypass.sql` | FIND-05 | `forms_validate_publish` trigger: enforce questions ≥1, auth, audit on publish |

### Modified Files (tracked)

| File | Change |
|------|--------|
| `src/lib/queries.test.ts` | Fixed `fakeSession()` type: `token_type: "bearer" as const`, full `User` shape |
| `e2e/events.test.ts` | Added RSVP going→not-going test (exercises fixed `set_rsvp`) |
| `src/lib/auth/oauth.ts` | Added `passwordRecoveryRedirectUrl()` returning `/reset-password` |
| `src/lib/auth/oauth.test.ts` | Tests for `passwordRecoveryRedirectUrl` allow-list |
| `src/lib/queries.test.ts` | Updated `useResetPassword` suite (recovery-session gating, redirect expectations) |
| `src/lib/queries.ts` | `useResetPassword` recovery-session gating; `useForgotPassword` redirect to `/reset-password` |
| `src/routes/clubs/$clubId/finance.tsx` | PGRST201 fix: `profiles!dues_user_id_fkey` + plural→singular `profile` mapping |
| `src/routes/clubs/$clubId/funds.tsx` | PGRST201 fix: `profiles!dues_user_id_fkey` + plural→singular `profile` mapping on dues embed |
| `supabase/tests/finding_04_financial_audit_integrity.sql` | Test 29: filter by specific voided transaction ID in description |

### New Test Files (untracked)

| File | Purpose |
|------|---------|
| `e2e/finance-ops.test.ts` | 5 tests: void, duplicate void, unauthorized, dues export scope |
| `e2e/funds.test.ts` | 4 tests: dues roster PGRST201, roster name/grade, join-request acceptance, `manage_membership` denial |
| `e2e/password-recovery.test.ts` | 3 passing token scenarios + 1 `test.fixme` (emailed link gap) |
| `src/lib/auth/recovery-session.test.ts` | Unit tests for capture/mark/is/clear |
| `src/lib/auth/oauth.test.ts` | `passwordRecoveryRedirectUrl` allow-list tests |
| `src/lib/queries.members.test.ts` | Unit tests pinning `profiles`→`profile` mapping for both hooks |
| `supabase/tests/finding_01_02_membership_identity_leadership.sql` | FIND-01/02 pgTAP tests (19 tests) |
| `supabase/tests/finding_03_administrator_authority.sql` | FIND-03 pgTAP tests (16 tests) |
| `supabase/tests/finding_04_financial_audit_integrity.sql` | FIND-04 pgTAP tests (33 tests) |
| `supabase/tests/finding_05_events_rsvp_attendance.sql` | FIND-05 pgTAP tests (12 tests) |
| `supabase/tests/finding_06_rate_limiter.sql` | FIND-06 pgTAP tests (10 tests) |
| `supabase/tests/finding_08_10_void_dues_idempotency.sql` | FIND-08/10 pgTAP tests (15 tests) |

### Pre-existing from Prior Sessions (preserved)

| File | Purpose |
|------|---------|
| `e2e/finance-ops.test.ts` | 5 finance void/offset tests |
| `e2e/funds.test.ts` | 4 funds/dues tests |
| `e2e/password-recovery.test.ts` | 3 passing + 1 fixme |
| `supabase/migrations/20261211000000_fix_enum_status_case_bugs.sql` | Fixes `review_membership`, `set_rsvp`, `review_application` enum casts |

## WHAT DIDN'T WORK

| Approach | Why It Failed | Resolution |
|----------|---------------|------------|
| RLS `WITH CHECK` with `old.user_id` | `old` not available in policy expressions | Moved identity pinning to BEFORE UPDATE trigger |
| `count(*)` in `check_rate_limit` | Unique constraint on `(key, operation)` makes count always 0/1 | Changed to `coalesce(count, 0)` reading stored column |
| `void_transaction` double-void without guard | No check for `voided_at IS NOT NULL` | Added `already_voided` guard in function |
| `mark_dues_paid` duplicate income | No idempotency check | Early return if `status = 'paid'` |
| `rsvps_insert_via_rpc` policy | Only checked `user_id = auth.uid()` | Added membership + `rsvp_enabled` + status validation |
| `events_insert_leader` / `attendance_insert_leader` | No business rule validation | Added date/kind/status/source validation |
| `dues_write` policy direct status change | Allowed `status = 'paid'` directly | Trigger blocks status changes; policy unchanged |
| `add_transaction` audit bypass | Direct INSERT skips `private.record_audit` | Centralized `transactions_audit` trigger on INSERT/UPDATE/DELETE |
| `amount > 0` constraint | Blocks legitimate refunds | Accepted: use `void_transaction` for reversals |
| `correct_attendance`/`veto_rsvp`/`publish_form` SECURITY INVOKER | Called `private.record_audit` revoked from `authenticated` | Made SECURITY DEFINER (like `finalize_attendance`) |
| Form publish bypass via direct UPDATE | `forms_write` policy `FOR ALL` no status guard | `forms_validate_publish` trigger on BEFORE UPDATE |
| `transactions_block_delete` blocking cascade | Unconditional `return null` | Allow when club no longer exists (`NOT EXISTS clubs`) |

## GOTCHAS

**Environment:**
- `.env` at project root (gitignored) — contains local Supabase credentials + service-role key. **Never read, print, or commit.**
- `VITE_TURNSTILE_SITE_KEY` empty locally (CAPTCHA off)
- `VITE_AUTH_REDIRECT_ORIGINS=http://localhost:8080,http://127.0.0.1:8080` in `.env` for local password recovery
- `supabase config.toml` tracked — **do not modify** (invalid keys break `supabase stop`)
- `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` point to local stack (`http://127.0.0.1:54321`)

**Commands that must run in order:**
1. `supabase start` (starts local stack: ports 54321/54322/54324)
2. `npm run dev` (starts Vite dev server on 8080)
3. `npx playwright test` (reuseExistingServer: true, expects dev server on 8080)

**Database-specific:**
- `supabase db reset --local` applies all 79 migrations + seed.sql
- `supabase db diff` shows no schema changes (migrations match DB)
- `supabase db query -f /dev/stdin << 'EOF' ... EOF` for ad-hoc SQL
- `npx supabase db query -f /dev/stdin << 'EOF' ... EOF` for multi-statement queries
- `supabase migration list` shows local vs remote (11 new migrations local-only)

**TypeScript gotchas:**
- `token_type` in Supabase Session is literal `'bearer'` — use `as const`
- `User` interface requires `app_metadata`, `user_metadata`, `aud`, `created_at`
- `has_club_permission` takes `(uuid, club_permission)` enum, not text

**Windows-specific:**
- `npm run test` (Vitest) and `npm run build` blocked by missing `@rolldown/binding-win32-x64-msvc`
- Playwright works; Vitest/build require Linux or fixed Windows toolchain
- `npm run lint` baseline 29,862 problems (CRLF/prettier in untouched files) — do not fix globally

**Deployment-specific:**
- Cloudflare Workers deployment via `wrangler.jsonc` (vars are placeholders)
- Requires `CLOUDFLARE_API_TOKEN` for wrangler commands
- Local Supabase project ref: `omcddzmtjqhrsxdxiewn`
- No staging Supabase project provisioned
- No Cloudflare API token available in environment

## NEXT STEPS

### Task 1: Provision Staging Infrastructure
**Acceptance criteria:**
- Staging Supabase project provisioned; project ref provided
- Cloudflare API token created with Workers + Zone permissions
- Local migrations (79) pushed to staging Supabase
- SMTP/Resend credentials configured in Cloudflare dashboard secrets
- Turnstile site/secret keys configured in Cloudflare + Supabase auth
- Staging auth redirect origins added to Supabase auth config

**Commands:**
```bash
# 1. Provision staging Supabase (via dashboard or CLI)
# 2. Link local to staging
supabase link --project-ref <staging-ref>

# 3. Push all 79 migrations
supabase db push

# 4. Verify pgTAP on staging
supabase test db

# 5. Configure Cloudflare Worker vars (via dashboard or wrangler)
# VITE_SUPABASE_URL, VITE_SUPABASE_PUBLISHABLE_KEY, VITE_TURNSTILE_SITE_KEY

# 6. Deploy to Cloudflare staging
npx wrangler deploy --env staging
```

### Task 2: Remote Staging Browser Smoke Tests
**Acceptance criteria:**
- Staging URL loads over HTTPS, no broken assets
- Student journey: sign in, browse clubs, join, RSVP, view calendar
- Leader journey: dashboard, events, attendance, forms (publish), finance (void)
- Admin journey: admin login (neutral confirmation), admin routes protected
- No production data exposed; test accounts only
- Mobile viewport basic check (manual)

**Commands:**
```bash
# Open staging URL in browser
# Run targeted Playwright tests against staging (if configured)
npx playwright test --project=staging  # if staging config added
```

### Task 3: Restricted Pilot Go/No-Go Decision
**Acceptance criteria:**
- All P0/P1 gates pass on staging (same as local)
- SMTP/Resend + Turnstile + rate limiting verified on staging
- Legal review (COPPA/FERPA) completed or waiver documented
- Backup/restore procedure tested on staging
- Rollback plan documented
- Founder signs off on restricted pilot scope (5–10 users, supervised)

**Deliverable:** `PILOT_READINESS.md` with GO/NO-GO recommendation and evidence.

---

## UNSURE / OPEN QUESTIONS

| Item | Status |
|------|--------|
| Staging Supabase provisioning | Founder must provision |
| Cloudflare API token | Founder must create |
| Production SMTP/Resend account | Not available |
| Cloudflare rate limiting config | Worker + WAF rules needed |
| FERPA/COPPA legal review | Not scheduled |
| Account deletion/export implementation | Not started |
| Backup/restore verification | Not tested |
| Mobile viewport automated tests | Not configured |
| Accessibility audit | Not scheduled |
| CI/CD pipeline | Not configured |