# CODEMAP

_Generated: 2026-12-21_

## Tree

```
clubset/
├── .agents/
│   ├── handoff/          # session handoff notes
│   └── skills/           # installed OpenCode skills
├── .claude/.gitignore
├── .codex/hooks.json
├── .env.example
├── .gitignore
├── .impeccable/config.json
├── .lovable/
│   ├── mcp/manifest.json
│   ├── north-star/north-star.md
│   ├── plan.md
│   ├── plan/turn-on-leaked-password-protection-2026-11-06.md
│   └── project.json
├── .opencode/commands/impeccable.md
├── ACCESSIBILITY_CONTRAST_AUDIT.md
├── AGENTS.md             # project rules (performance, security, RLS grants)
├── CODEMAP.md
├── HANDOFF.md
├── PRODUCT.md
├── README.md
├── SECURITY_NOTES.md     # threat model, accepted risks
├── components.json
├── docs/superpowers/
│   ├── plans/
│   └── specs/
├── e2e/                  # Playwright E2E specs
│   ├── admin.test.ts
│   ├── attendance.test.ts
│   ├── auth.test.ts
│   ├── clubs.test.ts
│   ├── events.test.ts
│   ├── finance.test.ts
│   ├── finance-ops.test.ts
│   ├── funds.test.ts
│   ├── helpers.ts
│   └── password-recovery.test.ts
├── eslint.config.js
├── finance-demo.html
├── notification-dropdown-demo*.html
├── otter-preview.html
├── package.json
├── package-lock.json
├── playwright.config.ts
├── playwright.staging.config.ts
├── public/
│   ├── assets/otter-*.webp
│   ├── fonts/plus-jakarta-sans/
│   ├── favicon.ico
│   └── robots.txt
├── scripts/
│   ├── check-sql.ts      # parses every migration with libpg-query
│   ├── sql-error.ts
│   └── verify-admin-auth.sql
├── skills-lock.json
├── src/
│   ├── components/
│   │   ├── app-shell.tsx        # RequireAuth, AppShell, PageHeader (shadcn Sidebar)
│   │   ├── auth/
│   │   │   ├── google-auth-button.tsx
│   │   │   └── turnstile-widget.tsx
│   │   ├── club/ClubShell.tsx   # club-scoped layout shell
│   │   ├── otter/OtterBuddy.tsx
│   │   └── ui/                  # shadcn/ui primitives (button, card, sidebar, tooltip, ...)
│   ├── hooks/use-mobile.tsx     # useIsMobile
│   ├── integrations/supabase/   # supabase clients, auth middleware/attacher, cron auth, types
│   ├── lib/
│   │   ├── auth/              # context (useAuth), permissions, oauth, recovery-session, tests
│   │   ├── domain.ts          # club/event/attendance constants, TABLE_TEMPLATES, ALL_PERMISSIONS
│   │   ├── csv.ts             # csvEscape (RFC 4180 + formula-injection protection)
│   │   ├── finance/csv-export.ts  # transactionsToCsv, duesToCsv
│   │   ├── error-capture.ts   # out-of-band error capture for server.ts
│   │   ├── error-page.ts      # fallback HTML error page
│   │   ├── hooks/             # use-club, use-club-access, use-debounced-value
│   │   ├── mcp/               # Lovable MCP server + tools (disabled at /mcp)
│   │   ├── motion.ts          # shared animation timings/classes
│   │   ├── queries.ts         # TanStack Query hooks (useAdminLogin, useClubSearch, useApplyToClub, ...)
│   │   ├── security/          # passwords, pwned-passwords, auth-rate-limit, turnstile
│   │   ├── supabase/          # client, public-config
│   │   ├── types/database.ts  # hand-maintained Database types
│   │   ├── utils.ts           # cn(...)
│   │   └── *.test.ts(x)       # colocated unit tests
│   ├── router.tsx
│   ├── routeTree.gen.ts
│   ├── server.ts
│   ├── start.ts
│   ├── styles.css
│   ├── routes/
│   │   ├── __root.tsx
│   │   ├── admin.tsx          # Administrator dashboard (gated: account_type === administrator)
│   │   ├── calendar.tsx
│   │   ├── forgot-password.tsx
│   │   ├── index.tsx          # home / club discovery
│   │   ├── login.tsx          # Student + Administrator tabs; allowlist pre-check
│   │   ├── mcp.ts             # /mcp disabled (404)
│   │   ├── my-clubs.tsx
│   │   ├── notifications.tsx
│   │   ├── onboarding.tsx
│   │   ├── reset-password.tsx
│   │   ├── settings.tsx
│   │   ├── signup.tsx
│   │   ├── [.]lovable.oauth.consent.tsx
│   │   ├── [.well-known]/oauth-protected-resource.ts  # 404 (MCP disabled)
│   │   ├── clubs/
│   │   │   ├── new.tsx
│   │   │   └── $clubId/
│   │   │       ├── index.tsx
│   │   │       ├── announcements.tsx
│   │   │       ├── attendance.tsx
│   │   │       ├── calendar.tsx
│   │   │       ├── chat.tsx
│   │   │       ├── data.tsx
│   │   │       ├── events.tsx
│   │   │       ├── finance.tsx
│   │   │       ├── forms.tsx    # form publish/responses + CSV export (csvEscape)
│   │   │       ├── funds.tsx    # financial transactions + dues
│   │   │       ├── leadership.tsx
│   │   │       ├── members.tsx
│   │   │       └── settings.tsx
│   │   └── README.md
│   └── test/                  # vitest (jsdom)
│       ├── app-routing.test.tsx
│       ├── auth-session-landing.test.tsx
│       ├── email-link-landing.test.tsx
│       ├── login-captcha.test.tsx
│       ├── route-guardrail.test.tsx
│       ├── setup.ts
│       └── turnstile-widget.test.tsx
├── supabase/
│   ├── AUDIT_2026-10-24_schema_rls_indexes.md
│   ├── SCHEMA_RECONCILIATION_REPORT.md
│   ├── config.toml
│   ├── seed.sql               # developer placeholders only (no real admin emails)
│   ├── tests/                 # pgTAP
│   │   ├── attendance_finalize.sql
│   │   ├── club_lifecycle.sql
│   │   ├── data_table_rows.sql
│   │   ├── dues_lifecycle.sql
│   │   ├── finding_01_02_membership_identity_leadership.sql
│   │   ├── finding_03_administrator_authority.sql
│   │   ├── finding_04_financial_audit_integrity.sql
│   │   ├── finding_05_events_rsvp_attendance.sql
│   │   ├── finding_06_rate_limiter.sql
│   │   ├── finding_08_10_void_dues_idempotency.sql
│   │   ├── form_response_direct_write.sql
│   │   ├── form_response_review.sql
│   │   ├── profile_visibility.sql
│   │   ├── role_assignment_club_integrity.sql
│   │   ├── rsvp_notification_link.sql
│   │   └── transaction_void.sql
│   └── migrations/            # 78 forward-only migrations
│       ├── 20260101000001_core_schema.sql
│       ├── 20260101000002_clubs.sql                       # club_verifications, student_verification_count()
│       ├── 20260101000003_events_attendance.sql
│       ├── 20260101000004_chat.sql
│       ├── 20260101000005_finances.sql
│       ├── 20260101000006_forms.sql
│       ├── 20260101000007_data_tables.sql
│       ├── 20260101000008_leadership.sql
│       ├── 20260101000009_notifications.sql
│       ├── 20260101000100_update_admin_allowlist.sql
│       ├── 20260101000200_update_admin_authorization.sql
│       ├── 20260101000210_fix_search_clubs.sql
│       ├── 20260101000220_fix_search_clubs_orderby.sql
│       ├── 20260101000300_harden_profiles_security.sql
│       ├── 20261003000536_*.sql through 20261003001201_*.sql (auto-generated, 6 files)
│       ├── 20261003001241_*.sql  # RLS hardening baseline (function grants)
│       ├── 20261018000000_admin_allowlist_authorization.sql
│       ├── 20261019000000_performance_indexes.sql
│       ├── 20261019000100_restore_rls_policy_helper_grants.sql  # restores 8 policy predicate EXECUTE grants
│       ├── 20261019000200_authorize_administrator.sql
│       ├── 20261020021156_*.sql (auto-generated)          # guard_club_status_change()
│       ├── 20261024204857_harden_attendance_stats_and_notify_grants.sql
│       ├── 20261025001325_harden_default_function_privileges.sql
│       ├── 20261025001656_revert_inert_default_function_privileges.sql
│       ├── 20261025002233_restore_profiles_select_for_authenticated.sql
│       ├── 20261025005921_authorize_second_administrator.sql
│       ├── 20261026000100_fix_club_read_access.sql        # restrictive clubs_select_school
│       ├── 20261026000200_fix_membership_attendance_audit.sql
│       ├── 20261026000300_fix_leadership_forms_data.sql
│       ├── 20261026000400_rls_and_index_performance.sql   # 30 policy rewrites, 30 FK indexes
│       ├── 20261101182137_administrator_allowlist_precheck.sql  # anon-callable boolean pre-check
│       ├── 20261101182953_lock_admin_allowlist_from_anon.sql
│       ├── 20261102000000_search_clubs_set_based.sql
│       ├── 20261103000000_open_student_signup_and_lock_allowlist.sql
│       ├── 20261104000000_fix_write_path_bugs.sql
│       ├── 20261106000000_restrict_anonymous_authenticated_role.sql
│       ├── 20261107000000_add_auth_rate_limiting.sql
│       ├── 20261107000001_fix_clubs_select_school_policy.sql
│       ├── 20261107000002_revoke_admin_allowlist_client_grants.sql
│       ├── 20261107000003_restrict_profile_column_exposure.sql
│       ├── 20261111014718_lock_rate_limits_table.sql
│       ├── 20261112000000_grant_profile_self_update_columns.sql
│       ├── 20261117000000_student_only_club_creation_and_verification.sql
│       ├── 20261117000100_provision_and_revoke_founder_on_club_decision.sql  # review_club()
│       ├── 20261117000200_fix_finalize_attendance_definer.sql
│       ├── 20261118000000_fix_form_response_direct_write.sql
│       ├── 20261118000001_role_assignment_club_integrity.sql
│       ├── 20261118000002_same_school_profile_visibility.sql
│       ├── 20261121000000_fix_rsvp_notification_link.sql
│       ├── 20261121000001_force_positive_dues_amounts.sql   # dues amount > 0 (F-01)
│       ├── 20261121000002_remove_receipt_management.sql     # drops receipt_path, receipt policies
│       ├── 20261128000000_enforce_club_approval_verification_threshold.sql  # review_club() needs 3 verifications
│       ├── 20261128000001_void_transaction.sql
│       ├── 20261129000000_grant_table_privileges_to_authenticated.sql
│       ├── 20261129000200_restore_profiles_anon_denial_and_grant_view_select.sql
│       ├── 20261129000300_grant_service_role_app_table_privileges.sql
│       ├── 20261129000400_fix_profiles_rls_infinite_recursion.sql
│       ├── 20261130000000_fix_profiles_trigger_pg_authid_privilege.sql
│       ├── 20261206000000_remove_rsvp_auto_confirm_from_finalize.sql
│       ├── 20261211000000_fix_enum_status_case_bugs.sql
│       ├── 20261213000001_fix_membership_ownership_pin.sql   # FIND-01
│       ├── 20261213000002_prevent_admin_self_appointment.sql # FIND-03
│       ├── 20261213000003_require_active_membership_for_leadership.sql  # FIND-02
│       ├── 20261213000004_financial_integrity_guards.sql    # FIND-04
│       ├── 20261213000005_event_rsvp_attendance_integrity.sql # FIND-05
│       ├── 20261213000006_fix_rate_limiter_counter.sql       # FIND-06
│       ├── 20261213000007_void_dues_idempotency.sql          # FIND-08
│       ├── 20261214000001_fix_dues_payment_trigger.sql       # FIND-10
│       ├── 20261214000002_fix_admin_authority.sql            # FIND-03
│       ├── 20261214000003_fix_financial_audit_integrity.sql  # FIND-04
│       ├── 20261215000001_fix_attendance_form_audit_permissions.sql
│       ├── 20261215000002_fix_transaction_cascade_delete.sql
│       └── 20261215000003_fix_form_publish_bypass.sql
├── tsconfig.json
├── vite.config.ts
├── vitest.config.ts
└── wrangler.jsonc            # Cloudflare Worker public vars
```

## Files

### src/components/app-shell.tsx
_RequireAuth, AppShell, PageHeader — the RequireAuth/AppShell layout used by every route_
- L54 `export function RequireAuth({ children })`
- L110 `export function AppShell({ children })`
- L300 `export function PageHeader({ title, description, actions })`

### src/lib/csv.ts
_Escape a CSV field per RFC 4180, plus formula-injection protection (leading whitespace stripped before the prefix check)_
- L2 `export function csvEscape(value: string)`

### src/lib/finance/csv-export.ts
_Pure CSV builders for financial records (RFC 4180 via csvEscape; RLS enforces scoping)_
- L26 `export function transactionsToCsv(transactions)`
- L43 `export function duesToCsv(...)`

### src/lib/hooks/use-club-access.ts
_Club access control — returns club + permission boolean (safe defaults when not loaded)_
- L11 `export function useClubAccess(clubId, permission?)`

### src/lib/hooks/use-club.ts
_Club context hook — batches getUser() + club read, then memberships/role_assignments in parallel_
- L19 `export function useClubContext(clubId: string)`

### src/lib/auth/permissions.ts
_UI permission helpers — show only, never enforce_
- L26 `export function can(permissions, needed)`
- L30 `export function isLeader(context)`
- L34 `export function isActiveMember(context)`
- L42 `export function managementSections(context)`
- L105 `export function quickActions(context)`

### src/lib/auth/oauth.ts
_Auth redirect and error helpers shared by /login and /signup (pure functions)_
- L37 `export function oauthRedirectUrl(origin?)`
- L80 `export function emailRedirectUrl(origin?)`
- L92 `export function passwordRecoveryRedirectUrl(origin?)`
- L114 `export function parseOAuthError(raw)`
- L138 `export function oauthErrorMessage(error)`
- L156 `export function removeOAuthErrorParams(href)`

### src/lib/auth/recovery-session.ts
_Marks/clears the browser session created by a password-recovery link_
- L40 `export function captureRecoveryTokenFromUrl(href)`
- L57 `export function markRecoverySession(session)`
- L62 `export function isRecoverySession(session)`
- L68 `export function clearRecoverySession()`

### src/lib/queries.ts
_TanStack Query hooks — reads via RLS-governed tables or Postgres RPCs_
- L97 `export function useAdminLogin()` — allowlist pre-check before signInWithOtp; verdict never reported
- L167 `export async function requestAdministratorActivation()`
- L184 `export function useViewerId()`
- L535 `export function useClubSearch(filters)`
- L737 `export function useApplyToClub()`
- L1172 `export function useAdminClubOverview(enabled = true)` — gated, admin-only

### src/lib/security/auth-rate-limit.functions.ts
_Server-enforced rate limiting for auth email operations_
- L114 `export const enforceAuthRateLimit`

### src/lib/types/database.ts
_Hand-maintained Database types_

### src/integrations/supabase/types.ts
_Supabase-generated Database types_

### supabase/migrations/20261020021156_*.sql
_guard_club_status_change() — BEFORE UPDATE OF status trigger; enforces 3-verification for non-admin changes (admins/service_role bypass via current_user)_

### supabase/migrations/20261117000100_provision_and_revoke-founder_on_club_decision.sql
_review_club(target_club, approved, note) — SECURITY DEFINER administrator decision; provisions/revokes founder membership and President role_

### supabase/migrations/20261128000000_enforce_club_approval_verification_threshold.sql
_review_club() now requires student_verification_count(target_club) >= 3 before approving; keeps administrator auth check, SECURITY DEFINER, search_path = public_

### supabase/migrations/20261215000003_fix_form_publish_bypass.sql
_Blocks direct UPDATE forms SET status = 'published' via RLS in favor of the publish RPC_
