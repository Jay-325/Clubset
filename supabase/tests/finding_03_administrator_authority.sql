-- ============================================================================
-- Clubset :: FIND-03 :: administrator authority (pgTAP)
--
-- Intended model under test:
--   * school-wide administrator status only via the developer-managed
--     admin_allowlist + activate_administrator()
--   * club presidents (manage_settings) may NOT appoint school-wide
--     administrators and may NOT self-appoint club administrators
--   * ordinary students cannot appoint anyone
--   * school administrators' operations keep working
--
-- VERIFIES FIXES: manage_settings leaders can NO LONGER appoint/remove
-- club administrators. Self-appointment blocked. School administrators
-- retain full club_administrators management including self-linking.
--
-- Runs fully inside one transaction: all fixtures roll back.
-- ============================================================================

begin;

set local search_path = public, extensions;
create extension if not exists pgtap;

select plan(16);

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------
insert into public.schools (id, name, slug, email_domain)
values ('00000000-0000-0000-0000-00000000f3ff', 'F3 School', 'f3-school', 'f3.invalid')
on conflict (id) do nothing;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at)
values
  ('00000000-0000-0000-0000-00000000f301', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin@f3.invalid',     '', now()),
  ('00000000-0000-0000-0000-00000000f302', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'president@f3.invalid', '', now()),
  ('00000000-0000-0000-0000-00000000f303', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'student@f3.invalid',   '', now()),
  ('00000000-0000-0000-0000-00000000f304', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'allow@c3.invalid',     '', now())
on conflict (id) do nothing;

update public.profiles
set school_id = '00000000-0000-0000-0000-00000000f3ff',
    account_type = 'student'
where id in (
  '00000000-0000-0000-0000-00000000f302',
  '00000000-0000-0000-0000-00000000f303',
  '00000000-0000-0000-0000-00000000f304'
);

update public.profiles
set account_type = 'administrator'
where id = '00000000-0000-0000-0000-00000000f301';

insert into public.clubs (id, school_id, name, type, commitment, founder_id, status)
values (
  '00000000-0000-0000-0000-00000000f310', '00000000-0000-0000-0000-00000000f3ff',
  'F3 Club', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f302', 'approved'
);

insert into public.memberships (club_id, user_id, status, joined_at)
values
  ('00000000-0000-0000-0000-00000000f310', '00000000-0000-0000-0000-00000000f302', 'active', now()),
  ('00000000-0000-0000-0000-00000000f310', '00000000-0000-0000-0000-00000000f303', 'active', now());

insert into public.leadership_roles (id, club_id, name, permissions, is_review_supervisor)
values (
  '00000000-0000-0000-0000-00000000f320',
  '00000000-0000-0000-0000-00000000f310',
  'President',
  array['manage_settings', 'manage_membership']::public.club_permission[],
  false
);

insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
values (
  '00000000-0000-0000-0000-00000000f320', '00000000-0000-0000-0000-00000000f310',
  '00000000-0000-0000-0000-00000000f302', '00000000-0000-0000-0000-00000000f302'
);

-- Fixture link: school administrator already linked to the club
insert into public.club_administrators (club_id, administrator_id, linked_by)
values (
  '00000000-0000-0000-0000-00000000f310',
  '00000000-0000-0000-0000-00000000f301',
  '00000000-0000-0000-0000-00000000f301'
);

-- Developer-managed allowlist entry (operator action; direct DB access)
insert into public.admin_allowlist (school_id, email, full_name)
values ('00000000-0000-0000-0000-00000000f3ff', 'allow@c3.invalid', 'Allowlisted Admin');

-- ===========================================================================
-- A. Club administrator appointment authority
-- ===========================================================================

-- FIX VERIFICATION: manage_settings president CANNOT appoint another user
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f302"}', true);

select throws_ok(
  $$insert into public.club_administrators (club_id, administrator_id, linked_by)
    values ('00000000-0000-0000-0000-00000000f310',
            '00000000-0000-0000-0000-00000000f303',
            '00000000-0000-0000-0000-00000000f302')$$,
  '42501', null,
  'FIND-03 FIXED: manage_settings president cannot appoint another user as club administrator'
);

select is(
  public.is_club_admin('00000000-0000-0000-0000-00000000f310'),
  false,
  'FIND-03: president is not club admin'
);

reset role;

-- Self-appointment is rejected (for non-administrators)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f303"}', true);

select throws_ok(
  $$insert into public.club_administrators (club_id, administrator_id, linked_by)
    values ('00000000-0000-0000-0000-00000000f310',
            '00000000-0000-0000-0000-00000000f303',
            '00000000-0000-0000-0000-00000000f303')$$,
  '42501', null,
  'FIND-03: self-appointment is rejected'
);

reset role;

-- Ordinary (never-appointed) student cannot appoint anyone
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f304"}', true);

select throws_ok(
  $$insert into public.club_administrators (club_id, administrator_id, linked_by)
    values ('00000000-0000-0000-0000-00000000f310',
            '00000000-0000-0000-0000-00000000f302',
            '00000000-0000-0000-0000-00000000f304')$$,
  '42501', null,
  'FIND-03: ordinary student cannot appoint an administrator'
);

reset role;

-- FIX VERIFICATION: president CANNOT REMOVE a school administrator's club link
-- RLS silently blocks DELETE (0 rows affected) for non-administrators
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f302"}', true);

delete from public.club_administrators
where club_id = '00000000-0000-0000-0000-00000000f310'
  and administrator_id = '00000000-0000-0000-0000-00000000f301';

reset role;

select is(
  (select count(*)::integer from public.club_administrators
   where club_id = '00000000-0000-0000-0000-00000000f310'
     and administrator_id = '00000000-0000-0000-0000-00000000f301'),
  1,
  'FIND-03 FIXED: school administrator link remains after attempted removal (RLS blocks DELETE)'
);

-- Authorized school-admin operations work: can link themselves (no over-blocking)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f301"}', true);

-- First, remove the existing fixture link so we can test self-linking
delete from public.club_administrators
where club_id = '00000000-0000-0000-0000-00000000f310'
  and administrator_id = '00000000-0000-0000-0000-00000000f301';

select lives_ok(
  $$insert into public.club_administrators (club_id, administrator_id, linked_by)
    values ('00000000-0000-0000-0000-00000000f310',
            '00000000-0000-0000-0000-00000000f301',
            '00000000-0000-0000-0000-00000000f301')$$,
  'FIND-03 FIXED: school administrator can link themselves to a club'
);

select is(
  (select count(*)::integer from public.club_administrators
   where club_id = '00000000-0000-0000-0000-00000000f310'
     and administrator_id = '00000000-0000-0000-0000-00000000f301'),
  1,
  'FIND-03 FIXED: school administrator self-link took effect'
);

-- School administrator can link another administrator
select lives_ok(
  $$insert into public.club_administrators (club_id, administrator_id, linked_by)
    values ('00000000-0000-0000-0000-00000000f310',
            '00000000-0000-0000-0000-00000000f304',
            '00000000-0000-0000-0000-00000000f301')$$,
  'FIND-03: school administrator can link another administrator to a club'
);

reset role;

-- ===========================================================================
-- B. School-wide administrator authority
-- ===========================================================================

-- Direct profiles escalation is blocked (account_type not column-granted)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f303"}', true);

select throws_ok(
  $$update public.profiles
    set account_type = 'administrator'
    where id = '00000000-0000-0000-0000-00000000f303'$$,
  'P0001', null,
  'FIND-03: student cannot self-promote account_type via profiles'
);

-- Activation without an allowlist row fails
select throws_ok(
  $$select public.activate_administrator()$$,
  '42501', null,
  'FIND-03: activate_administrator refuses a non-allowlisted student'
);

reset role;

-- Activation with an allowlist row succeeds (the sanctioned path)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f304"}', true);

select lives_ok(
  $$select public.activate_administrator()$$,
  'FIND-03: allowlisted user activates administrator via the sanctioned path'
);

select is(
  (select account_type from public.profiles
   where id = '00000000-0000-0000-0000-00000000f304'),
  'administrator'::public.account_type,
  'FIND-03: allowlisted activation grants account_type = administrator'
);

reset role;

-- The allowlist itself stays client-inaccessible
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f302"}', true);

select throws_ok(
  $$select count(*) from public.admin_allowlist$$,
  '42501', null,
  'FIND-03: authenticated cannot read admin_allowlist'
);

select throws_ok(
  $$insert into public.admin_allowlist (school_id, email, full_name)
    values ('00000000-0000-0000-0000-00000000f3ff', 'x@c3.invalid', 'X')$$,
  '42501', null,
  'FIND-03: authenticated cannot write admin_allowlist'
);

reset role;

-- The one anon-callable pre-check answers boolean-only
set local role anon;

select is(
  public.check_administrator_allowlist('allow@c3.invalid'),
  true,
  'FIND-03: anon pre-check returns true for an allowlisted address'
);

select is(
  public.check_administrator_allowlist('nobody@c3.invalid'),
  false,
  'FIND-03: anon pre-check returns false for an unknown address'
);

reset role;

select * from finish();
rollback;