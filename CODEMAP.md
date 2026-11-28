# CODEMAP

_Generated: 2026-11-28_

## Tree

```
clubset/
├── .agents/
│   ├── handoff/          # session handoff notes
│   └── skills/           # installed OpenCode skills
├── .claude/.gitignore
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
├── components.json
├── docs/superpowers/
│   ├── plans/
│   └── specs/
├── eslint.config.js
├── finance-demo.html
├── notification-dropdown-demo*.html
├── otter-preview.html
├── package.json
├── package-lock.json
├── PRODUCT.md
├── public/
│   ├── assets/otter-*.webp
│   ├── fonts/plus-jakarta-sans/
│   ├── favicon.ico
│   └── robots.txt
├── README.md
├── scripts/
│   ├── check-sql.ts      # parses every migration with libpg-query
│   ├── sql-error.ts
│   └── verify-admin-auth.sql
├── SECURITY_NOTES.md     # threat model, accepted risks
├── skills-lock.json
├── src/
│   ├── components/
│   │   ├── app-shell.tsx        # RequireAuth, AppShell, PageHeader (rebuilt, uses shadcn Sidebar)
│   │   ├── auth/
│   │   │   ├── google-auth-button.tsx
│   │   │   └── turnstile-widget.tsx
│   │   ├── club/ClubShell.tsx   # club-scoped layout shell
│   │   ├── otter/OtterBuddy.tsx
│   │   └── ui/                  # shadcn/ui primitives (button, card, sidebar, tooltip, ...)
│   ├── hooks/use-mobile.tsx     # useIsMobile
│   ├── integrations/supabase/   # supabase client (anon), service-role proxy, auth middleware
│   ├── lib/
│   │   ├── auth/              # context (useAuth), permissions (can, managementSections), oauth
│   │   ├── domain.ts          # club/event/attendance constants, TABLE_TEMPLATES, ALL_PERMISSIONS
│   │   ├── csv.ts             # csvEscape (RFC 4180 + formula-injection protection)
│   │   ├── hooks/             # use-club, use-club-access, use-debounced-value
│   │   ├── queries.ts         # TanStack Query hooks (useAdminLogin, useClubSearch, useApplyToClub, ...)
│   │   ├── security/          # passwords, pwned-passwords, auth-rate-limit, turnstile
│   │   ├── supabase/          # client, public-config
│   │   ├── types/database.ts  # hand-maintained Database types
│   │   ├── utils.ts           # cn(...)
│   │   ├── queries.test.ts
│   │   ├── domain.test.ts
│   │   └── club-verification.test.tsx
│   ├── router.tsx
│   ├── routeTree.gen.ts
│   ├── server.ts
│   ├── start.ts
│   ├── styles.css
│   ├── routes/
│   │   ├── __root.tsx
│   │   ├── admin.tsx          # Administrator dashboard (gated: account_type === administrator)
│   │   ├── calendar.tsx
│   │   ├── index.tsx          # home / club discovery
│   │   ├── login.tsx          # Student + Administrator tabs; allowlist pre-check
│   │   ├── mcp.ts             # /mcp disabled (404)
│   │   ├── my-clubs.tsx
│   │   ├── notifications.tsx
│   │   ├── onboarding.tsx
│   │   ├── settings.tsx
│   │   ├── signup.tsx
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
│   │   ├── form_response_direct_write.sql
│   │   ├── form_response_review.sql
│   │   ├── profile_visibility.sql
│   │   ├── role_assignment_club_integrity.sql
│   │   └── rsvp_notification_link.sql
│   └── migrations/            # 58 forward-only migrations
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
│       ├── 20261003000536_*.sql through 20261003001201_*.sql (auto-generated, 7 files)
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
│       └── 20261128000000_enforce_club_approval_verification_threshold.sql  # review_club() needs 3 verifications
├── tsconfig.json
├── vite.config.ts
├── vitest.config.ts
└── wrangler.jsonc            # Cloudflare Worker public vars
```

## Files

### src/components/app-shell.tsx
_RequireAuth, AppShell, PageHeader — the RequireAuth/AppShell layout used by every route_
- L56 `export function RequireAuth({ children })`
- L112 `export function AppShell({ children })`
- L319 `export function PageHeader({ title, description, actions })`

### src/lib/csv.ts
_Escape a CSV field per RFC 4180, plus formula-injection protection (leading whitespace stripped before the prefix check)_
- L4 `export function csvEscape(value: string)`

### src/lib/hooks/use-club-access.ts
_Club access control — returns club + permission boolean (safe defaults when not loaded)_
- L11 `export function useClubAccess(clubId, permission?)`

### src/lib/hooks/use-club.ts
_Club context hook — batches getUser() + club read, then memberships/role_assignments in parallel_
- L15 `export function useClubContext(clubId: string)`

### src/lib/auth/permissions.ts
_UI permission helpers — show only, never enforce_
- L26 `export function can(permissions, needed)`
- L30 `export function isLeader(context)`
- L34 `export function isActiveMember(context)`
- L42 `export function managementSections(context)`
- L99 `export function quickActions(context)`

### src/lib/queries.ts
_TanStack Query hooks — reads via RLS-governed tables or Postgres RPCs_
- L69 `export function useAdminLogin()` — allowlist pre-check before signInWithOtp; verdict never reported
- L135 `export async function requestAdministratorActivation()`
- L152 `export function useViewerId()`
- L332 `export function useClubSearch(filters)`
- L521 `export function useApplyToClub()`
- L809 `export function useAdminClubOverview(enabled = true)` — gated, admin-only

### src/lib/security/auth-rate-limit.functions.ts
_Server-enforced rate limiting for auth email operations_
- L98 `export const enforceAuthRateLimit`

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

codemap: wrote CODEMAP.md (accurate tree + key files; 58 migrations listed)
