-- ============================================================================
-- Clubset :: FIND-08 + FIND-10 :: void & dues-payment idempotency (pgTAP)
--
-- FIND-08: first void succeeds; repeat void fails safely; unauthorized void
--          fails; no duplicate offsets or audit entries (sequential).
-- FIND-10: first payment succeeds; repeat payment creates no second income;
--          unauthorized payment fails; dues/transaction stay consistent.
--
-- CONCURRENCY: NOT COVERED here. pgTAP is single-session; a true race test
-- needs a second connection (e.g. dblink) whose committed fixtures would
-- persist outside this rollback-wrapped transaction. See handoff report.
--
-- Runs fully inside one transaction: all fixtures roll back.
-- ============================================================================

begin;

set local search_path = public, extensions;
create extension if not exists pgtap;

select plan(15);

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------
insert into public.schools (id, name, slug, email_domain)
values ('00000000-0000-0000-0000-00000000f8ff', 'F8 School', 'f8-school', 'f8.invalid')
on conflict (id) do nothing;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at)
values
  ('00000000-0000-0000-0000-00000000f801', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'treasurer@f8.invalid', '', now()),
  ('00000000-0000-0000-0000-00000000f802', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'member@f8.invalid',    '', now())
on conflict (id) do nothing;

update public.profiles
set school_id = '00000000-0000-0000-0000-00000000f8ff', account_type = 'student'
where id in ('00000000-0000-0000-0000-00000000f801', '00000000-0000-0000-0000-00000000f802');

insert into public.clubs (id, school_id, name, type, commitment, founder_id, status)
values (
  '00000000-0000-0000-0000-00000000f810', '00000000-0000-0000-0000-00000000f8ff',
  'F8 Club', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f801', 'approved'
);

insert into public.memberships (club_id, user_id, status, joined_at)
values
  ('00000000-0000-0000-0000-00000000f810', '00000000-0000-0000-0000-00000000f801', 'active', now()),
  ('00000000-0000-0000-0000-00000000f810', '00000000-0000-0000-0000-00000000f802', 'active', now());

insert into public.leadership_roles (id, club_id, name, permissions, is_review_supervisor)
values (
  '00000000-0000-0000-0000-00000000f820', '00000000-0000-0000-0000-00000000f810',
  'Treasurer', array['manage_finances']::public.club_permission[], false
);

insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
values (
  '00000000-0000-0000-0000-00000000f820', '00000000-0000-0000-0000-00000000f810',
  '00000000-0000-0000-0000-00000000f801', '00000000-0000-0000-0000-00000000f801'
);

insert into public.transactions (club_id, created_by, type, amount, category, description, occurred_on)
values
  ('00000000-0000-0000-0000-00000000f810', '00000000-0000-0000-0000-00000000f801', 'expense', 40.00, 'Supplies', 'f8-void-me',  current_date),
  ('00000000-0000-0000-0000-00000000f810', '00000000-0000-0000-0000-00000000f801', 'expense', 60.00, 'Supplies', 'f8-not-mine', current_date);

insert into public.dues (club_id, user_id, amount)
values ('00000000-0000-0000-0000-00000000f810', '00000000-0000-0000-0000-00000000f802', 25.00);

-- ===========================================================================
-- FIND-08 :: void idempotency (sequential)
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f801"}', true);

select lives_ok(
  $$select public.void_transaction(
       (select id from public.transactions where description = 'f8-void-me'),
       'duplicate entry')$$,
  'FIND-08: first authorized void succeeds'
);

select throws_ok(
  $$select public.void_transaction(
       (select id from public.transactions where description = 'f8-void-me'),
       'again')$$,
  '23514', null,
  'FIND-08: repeated void of the same transaction is rejected'
);

reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f802"}', true);

select throws_ok(
  $$select public.void_transaction(
       (select id from public.transactions where description = 'f8-not-mine'),
       'nope')$$,
  '42501', null,
  'FIND-08: member without manage_finances cannot void'
);

reset role;

select is(
  (select count(*)::integer from public.transactions
   where club_id = '00000000-0000-0000-0000-00000000f810'
     and category = 'Void'
     and description like 'Void of transaction%'),
  1,
  'FIND-08: exactly one offsetting transaction exists'
);

select is(
  (select count(*)::integer from public.audit_logs
   where action = 'transaction.voided'
     and object_id = (select id from public.transactions where description = 'f8-void-me')),
  1,
  'FIND-08: exactly one transaction.voided audit entry exists'
);

select is(
  (select voided_at is null from public.transactions where description = 'f8-not-mine'),
  true,
  'FIND-08: denied void left the target transaction untouched'
);

-- ===========================================================================
-- FIND-10 :: dues payment idempotency (sequential)
-- ===========================================================================

-- Member (no manage_finances) cannot mark own dues paid
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f802"}', true);

select throws_ok(
  $$select public.mark_dues_paid(
       (select id from public.dues
        where club_id = '00000000-0000-0000-0000-00000000f810'
          and user_id = '00000000-0000-0000-0000-00000000f802'))$$,
  '42501', null,
  'FIND-10: member cannot mark dues paid'
);

reset role;

select is(
  (select status from public.dues
   where club_id = '00000000-0000-0000-0000-00000000f810'
     and user_id = '00000000-0000-0000-0000-00000000f802'),
  'unknown'::public.dues_status,
  'FIND-10: denied payment left dues unpaid'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f801"}', true);

select lives_ok(
  $$select public.mark_dues_paid(
       (select id from public.dues
        where club_id = '00000000-0000-0000-0000-00000000f810'
          and user_id = '00000000-0000-0000-0000-00000000f802'))$$,
  'FIND-10: first authorized payment succeeds'
);

select throws_ok(
  $$select public.mark_dues_paid('00000000-0000-0000-0000-00000000f899')$$,
  'P0002', null,
  'FIND-10: payment on an unknown dues id raises not-found'
);

reset role;

select is(
  (select status from public.dues
   where club_id = '00000000-0000-0000-0000-00000000f810'
     and user_id = '00000000-0000-0000-0000-00000000f802'),
  'paid'::public.dues_status,
  'FIND-10: dues marked paid'
);

select is(
  (select count(*)::integer from public.transactions
   where club_id = '00000000-0000-0000-0000-00000000f810'
     and category = 'Dues Payment'),
  1,
  'FIND-10: exactly one income transaction recorded'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f801"}', true);

select lives_ok(
  $$select public.mark_dues_paid(
       (select id from public.dues
        where club_id = '00000000-0000-0000-0000-00000000f810'
          and user_id = '00000000-0000-0000-0000-00000000f802'))$$,
  'FIND-10: repeat payment returns the existing record (idempotent)'
);

reset role;

select is(
  (select count(*)::integer from public.transactions
   where club_id = '00000000-0000-0000-0000-00000000f810'
     and category = 'Dues Payment'),
  1,
  'FIND-10: repeat payment created no duplicate income transaction'
);

select is(
  (select transaction_id is not null from public.dues
   where club_id = '00000000-0000-0000-0000-00000000f810'
     and user_id = '00000000-0000-0000-0000-00000000f802'),
  true,
  'FIND-10: dues.transaction_id links to the income transaction (restored behavior)'
);

select * from finish();
rollback;
