-- ============================================================================
-- Clubset :: FIND-01 + FIND-02 :: membership identity pinning & leadership
-- requires active membership (pgTAP)
--
-- FIND-01: identity columns (id, user_id, club_id) are immutable for leaders
--          and students; permitted updates still work.
-- FIND-02: is_club_leader/has_club_permission require an ACTIVE membership;
--          non-members (even with a retained role assignment) have no
--          leadership permissions; school-admin exemption is same-school only.
--
-- Runs fully inside one transaction: all fixtures roll back.
-- ============================================================================

begin;

set local search_path = public, extensions;
create extension if not exists pgtap;

select plan(19);

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------
insert into public.schools (id, name, slug, email_domain)
values
  ('00000000-0000-0000-0000-00000000f1ff', 'F1 School', 'f1-school', 'f1.invalid'),
  ('00000000-0000-0000-0000-00000000f2ff', 'F2 School', 'f2-school', 'f2.invalid')
on conflict (id) do nothing;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at)
values
  ('00000000-0000-0000-0000-00000000f101', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'president@f1.invalid', '', now()),
  ('00000000-0000-0000-0000-00000000f102', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'member@f1.invalid',    '', now()),
  ('00000000-0000-0000-0000-00000000f103', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'outsider@f1.invalid',  '', now()),
  ('00000000-0000-0000-0000-00000000f105', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin@f1.invalid',     '', now()),
  ('00000000-0000-0000-0000-00000000f104', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin@f2.invalid',     '', now())
on conflict (id) do nothing;

update public.profiles
set school_id = '00000000-0000-0000-0000-00000000f1ff',
    account_type = 'student'
where id in (
  '00000000-0000-0000-0000-00000000f101',
  '00000000-0000-0000-0000-00000000f102',
  '00000000-0000-0000-0000-00000000f103',
  '00000000-0000-0000-0000-00000000f105'
);

-- Cross-school administrator
update public.profiles
set school_id = '00000000-0000-0000-0000-00000000f2ff',
    account_type = 'administrator'
where id = '00000000-0000-0000-0000-00000000f104';

-- Same-school administrator
update public.profiles
set account_type = 'administrator'
where id = '00000000-0000-0000-0000-00000000f105';

insert into public.clubs (id, school_id, name, type, commitment, founder_id, status)
values
  ('00000000-0000-0000-0000-00000000f110', '00000000-0000-0000-0000-00000000f1ff', 'F1 Club A', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f101', 'approved'),
  ('00000000-0000-0000-0000-00000000f111', '00000000-0000-0000-0000-00000000f1ff', 'F1 Club B', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f102', 'approved'),
  ('00000000-0000-0000-0000-00000000f112', '00000000-0000-0000-0000-00000000f2ff', 'F2 Club',   'recreational', 'medium', '00000000-0000-0000-0000-00000000f104', 'approved');

insert into public.memberships (club_id, user_id, status, joined_at)
values
  ('00000000-0000-0000-0000-00000000f110', '00000000-0000-0000-0000-00000000f101', 'active', now()),
  ('00000000-0000-0000-0000-00000000f110', '00000000-0000-0000-0000-00000000f102', 'active', now());

insert into public.leadership_roles (id, club_id, name, permissions, is_review_supervisor)
values (
  '00000000-0000-0000-0000-00000000f120',
  '00000000-0000-0000-0000-00000000f110',
  'President',
  array['manage_membership', 'manage_settings']::public.club_permission[],
  false
);

insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
values
  ('00000000-0000-0000-0000-00000000f120', '00000000-0000-0000-0000-00000000f110', '00000000-0000-0000-0000-00000000f101', '00000000-0000-0000-0000-00000000f101'),
  -- FIND-02: a role assignment retained by a user with NO membership row
  ('00000000-0000-0000-0000-00000000f120', '00000000-0000-0000-0000-00000000f110', '00000000-0000-0000-0000-00000000f103', '00000000-0000-0000-0000-00000000f101');

-- ===========================================================================
-- FIND-01 :: membership identity
-- ===========================================================================

-- A. President (manage_membership, active) cannot reassign identity

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f101"}', true);

select throws_ok(
  $$update public.memberships
    set user_id = '00000000-0000-0000-0000-00000000f103'
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  '42501', null,
  'FIND-01: president cannot reassign a membership to another user'
);

select throws_ok(
  $$update public.memberships
    set club_id = '00000000-0000-0000-0000-00000000f111'
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  '42501', null,
  'FIND-01: president cannot move a membership to another club'
);

select throws_ok(
  $$update public.memberships
    set id = '00000000-0000-0000-0000-00000000f199'
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  '42501', null,
  'FIND-01: president cannot change a membership id'
);

select lives_ok(
  $$update public.memberships
    set is_priority = true
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  'FIND-01: president can still make permitted updates (is_priority)'
);

-- B. Student cannot change own identity

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f102"}', true);

select throws_ok(
  $$update public.memberships
    set user_id = '00000000-0000-0000-0000-00000000f103'
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  '42501', null,
  'FIND-01: student cannot transfer own membership to another user'
);

select throws_ok(
  $$update public.memberships
    set club_id = '00000000-0000-0000-0000-00000000f111'
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  '42501', null,
  'FIND-01: student cannot move own membership to another club'
);

select lives_ok(
  $$update public.memberships
    set is_priority = false
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  'FIND-01: student can still set own is_priority'
);

select lives_ok(
  $$update public.memberships
    set status = 'removed'
    where club_id = '00000000-0000-0000-0000-00000000f110'
      and user_id = '00000000-0000-0000-0000-00000000f102'$$,
  'FIND-01: student can withdraw own membership (active -> removed)'
);

reset role;

-- ===========================================================================
-- FIND-02 :: leadership requires ACTIVE membership
-- ===========================================================================

-- C. Active leader retains permissions

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f101"}', true);

select is(
  public.has_club_permission('00000000-0000-0000-0000-00000000f110', 'manage_membership'),
  true,
  'FIND-02: active leader with manage_membership retains the permission'
);

select is(
  public.is_club_leader('00000000-0000-0000-0000-00000000f110'),
  true,
  'FIND-02: active leader is recognized as club leader'
);

reset role;

-- D. Remove the leader's membership -> permissions must vanish

update public.memberships
set status = 'removed', joined_at = null
where club_id = '00000000-0000-0000-0000-00000000f110'
  and user_id = '00000000-0000-0000-0000-00000000f101';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f101"}', true);

select is(
  public.has_club_permission('00000000-0000-0000-0000-00000000f110', 'manage_membership'),
  false,
  'FIND-02: removed leader loses has_club_permission'
);

select is(
  public.is_club_leader('00000000-0000-0000-0000-00000000f110'),
  false,
  'FIND-02: removed leader loses is_club_leader'
);

reset role;

-- Removed leader's UPDATE silently affects 0 rows (RLS hides the row)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f101"}', true);
update public.memberships
set is_priority = true
where club_id = '00000000-0000-0000-0000-00000000f110'
  and user_id = '00000000-0000-0000-0000-00000000f102';
reset role;

select is(
  (select is_priority from public.memberships
   where club_id = '00000000-0000-0000-0000-00000000f110'
     and user_id = '00000000-0000-0000-0000-00000000f102'),
  false,
  'FIND-02: removed leader cannot modify members (0-row update)'
);

-- Restore the leader (clear the caller identity: this is a back-office write)
select set_config('request.jwt.claims', '{}', true);

update public.memberships
set status = 'active', joined_at = now()
where club_id = '00000000-0000-0000-0000-00000000f110'
  and user_id = '00000000-0000-0000-0000-00000000f101';

-- E. Non-member with a retained role assignment has no leadership power

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f103"}', true);

select is(
  public.has_club_permission('00000000-0000-0000-0000-00000000f110', 'manage_membership'),
  false,
  'FIND-02: non-member holding a role assignment has no permissions'
);

select is(
  public.is_club_leader('00000000-0000-0000-0000-00000000f110'),
  false,
  'FIND-02: non-member holding a role assignment is not a leader'
);

reset role;

-- F. School-admin exemption is same-school only

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f105"}', true);

select is(
  public.is_club_admin('00000000-0000-0000-0000-00000000f110'),
  true,
  'FIND-02: same-school administrator is club admin without membership'
);

select is(
  public.has_club_permission('00000000-0000-0000-0000-00000000f110', 'manage_membership'),
  true,
  'FIND-02: same-school administrator holds club permissions without membership'
);

reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f104"}', true);

select is(
  public.is_club_admin('00000000-0000-0000-0000-00000000f110'),
  false,
  'FIND-02: cross-school administrator is NOT club admin'
);

select is(
  public.has_club_permission('00000000-0000-0000-0000-00000000f110', 'manage_membership'),
  false,
  'FIND-02: cross-school administrator has no club permissions'
);

reset role;

select * from finish();
rollback;
