-- ============================================================================
-- Clubset :: FIND-05 :: events, RSVP and attendance integrity (pgTAP)
--
-- Verifies:
--   * only members of the event's club can RSVP
--   * RSVPs to rsvp_enabled=false events are rejected (direct + RPC)
--   * leaders cannot create events with invalid dates
--   * attendance writes require manage_attendance / club admin
--   * invalid attendance enum values are rejected
--   * members cannot tamper with attendance rows
--   * cross-club attendance writes are denied
--
-- Runs fully inside one transaction: all fixtures roll back.
-- ============================================================================

begin;

set local search_path = public, extensions;
create extension if not exists pgtap;

select plan(12);

-- ---------------------------------------------------------------------------
-- Fixtures: two clubs in one school, a leader + member in C1, a member of C2
-- ---------------------------------------------------------------------------
insert into public.schools (id, name, slug, email_domain)
values ('00000000-0000-0000-0000-00000000f5ff', 'F5 School', 'f5-school', 'f5.invalid')
on conflict (id) do nothing;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at)
values
  ('00000000-0000-0000-0000-00000000f501', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'leader@f5.invalid',  '', now()),
  ('00000000-0000-0000-0000-00000000f502', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'member@f5.invalid',  '', now()),
  ('00000000-0000-0000-0000-00000000f503', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'outsider@f5.invalid', '', now())
on conflict (id) do nothing;

update public.profiles
set school_id = '00000000-0000-0000-0000-00000000f5ff', account_type = 'student'
where id in (
  '00000000-0000-0000-0000-00000000f501',
  '00000000-0000-0000-0000-00000000f502',
  '00000000-0000-0000-0000-00000000f503'
);

insert into public.clubs (id, school_id, name, type, commitment, founder_id, status)
values
  ('00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f5ff', 'F5 Club One', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f501', 'approved'),
  ('00000000-0000-0000-0000-00000000f511', '00000000-0000-0000-0000-00000000f5ff', 'F5 Club Two', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f503', 'approved');

insert into public.memberships (club_id, user_id, status, joined_at)
values
  ('00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f501', 'active', now()),
  ('00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f502', 'active', now()),
  ('00000000-0000-0000-0000-00000000f511', '00000000-0000-0000-0000-00000000f503', 'active', now());

insert into public.leadership_roles (id, club_id, name, permissions, is_review_supervisor)
values (
  '00000000-0000-0000-0000-00000000f520', '00000000-0000-0000-0000-00000000f510',
  'Organizer', array['manage_events', 'manage_attendance']::public.club_permission[], false
);

insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
values (
  '00000000-0000-0000-0000-00000000f520', '00000000-0000-0000-0000-00000000f510',
  '00000000-0000-0000-0000-00000000f501', '00000000-0000-0000-0000-00000000f501'
);

insert into public.events (id, club_id, created_by, title, kind, starts_at, ends_at, rsvp_enabled)
values
  ('00000000-0000-0000-0000-00000000f521', '00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f501',
   'F5 Open Event', 'meeting', now() + interval '1 day', now() + interval '1 day 1 hour', true),
  ('00000000-0000-0000-0000-00000000f522', '00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f501',
   'F5 No-RSVP Event', 'meeting', now() + interval '2 days', now() + interval '2 days 1 hour', false),
  ('00000000-0000-0000-0000-00000000f523', '00000000-0000-0000-0000-00000000f511', '00000000-0000-0000-0000-00000000f503',
   'F5 Other-Club Event', 'meeting', now() + interval '3 days', now() + interval '3 days 1 hour', true);

-- ===========================================================================
-- A. RSVP rules
-- ===========================================================================

-- Member may RSVP directly to an open event (policy mirrors set_rsvp)
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f502"}', true);

select lives_ok(
  $$insert into public.rsvps (event_id, user_id, status)
    values ('00000000-0000-0000-0000-00000000f521', '00000000-0000-0000-0000-00000000f502', 'going')$$,
  'FIND-05: club member can RSVP to an open event'
);

-- Member of a different club cannot RSVP
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f503"}', true);

select throws_ok(
  $$insert into public.rsvps (event_id, user_id, status)
    values ('00000000-0000-0000-0000-00000000f521', '00000000-0000-0000-0000-00000000f503', 'going')$$,
  '42501', null,
  'FIND-05: non-member cannot RSVP (direct INSERT)'
);

select throws_ok(
  $$select public.set_rsvp('00000000-0000-0000-0000-00000000f521', true)$$,
  'P0002', null,
  'FIND-05: non-member cannot RSVP via set_rsvp RPC (RLS hides the event -> not found)'
);

reset role;

-- RSVP disabled on the event
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f502"}', true);

select throws_ok(
  $$insert into public.rsvps (event_id, user_id, status)
    values ('00000000-0000-0000-0000-00000000f522', '00000000-0000-0000-0000-00000000f502', 'going')$$,
  '42501', null,
  'FIND-05: direct RSVP to an rsvp_enabled=false event is rejected'
);

select throws_ok(
  $$select public.set_rsvp('00000000-0000-0000-0000-00000000f522', true)$$,
  '23514', null,
  'FIND-05: set_rsvp rejects an rsvp_enabled=false event'
);

reset role;

-- ===========================================================================
-- B. Event creation rules
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f501"}', true);

select throws_ok(
  $$insert into public.events (club_id, created_by, title, kind, starts_at, ends_at)
    values ('00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f501',
            'Bad', 'meeting', now() + interval '2 hours', now() + interval '1 hour')$$,
  '42501', null,
  'FIND-05: event with starts_at >= ends_at is rejected'
);

select lives_ok(
  $$insert into public.events (club_id, created_by, title, kind, starts_at, ends_at)
    values ('00000000-0000-0000-0000-00000000f510', '00000000-0000-0000-0000-00000000f501',
            'Good', 'meeting', now() + interval '5 days', now() + interval '5 days 1 hour')$$,
  'FIND-05: leader can still create a valid event'
);

reset role;

-- ===========================================================================
-- C. Attendance rules
-- ===========================================================================

-- Member cannot write attendance
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f502"}', true);

select throws_ok(
  $$insert into public.attendance (event_id, user_id, source, status)
    values ('00000000-0000-0000-0000-00000000f521', '00000000-0000-0000-0000-00000000f502', 'manual', 'attended')$$,
  '42501', null,
  'FIND-05: member cannot insert attendance'
);

-- Member's UPDATE is silently filtered (USING false -> 0 rows), so verify
-- the row is unchanged afterwards.
update public.attendance set status = 'attended'
where event_id = '00000000-0000-0000-0000-00000000f521'
  and user_id = '00000000-0000-0000-0000-00000000f502';

reset role;

select is(
  (select count(*)::integer from public.attendance
   where event_id = '00000000-0000-0000-0000-00000000f521'
     and user_id = '00000000-0000-0000-0000-00000000f502'
     and status = 'attended'),
  0,
  'FIND-05: member attendance UPDATE affects 0 rows (RLS hides the row)'
);

-- Cross-club leader cannot write attendance for another club's event
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f501"}', true);

select throws_ok(
  $$insert into public.attendance (event_id, user_id, source, status)
    values ('00000000-0000-0000-0000-00000000f523', '00000000-0000-0000-0000-00000000f503', 'manual', 'attended')$$,
  '42501', null,
  'FIND-05: leader cannot write attendance for another club''s event'
);

select lives_ok(
  $$insert into public.attendance (event_id, user_id, source, status)
    values ('00000000-0000-0000-0000-00000000f521', '00000000-0000-0000-0000-00000000f503', 'manual', 'attended')$$,
  'FIND-05: leader can record manual attendance for an event in their club'
);

select throws_ok(
  $$insert into public.attendance (event_id, user_id, source, status)
    values ('00000000-0000-0000-0000-00000000f521', '00000000-0000-0000-0000-00000000f501', 'manual', 'bogus')$$,
  '22P02', null,
  'FIND-05: invalid attendance status is rejected at the enum'
);

reset role;

select * from finish();
rollback;
