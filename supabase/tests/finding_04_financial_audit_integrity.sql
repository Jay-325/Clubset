-- ============================================================================
-- Clubset :: FIND-04 :: financial integrity & audit coverage (pgTAP)
--
-- Verifies FIXES:
--   * unauthorized direct DML on transactions/dues is rejected
--   * business-rule validation triggers reject invalid writes
--   * AUDIT COVERAGE of every write path:
--       - RPCs (add_transaction / void_transaction) write audit rows via trigger
--       - direct INSERT/UPDATE by authorized finance manager NOW WRITES AUDIT
--       - direct DELETE is BLOCKED (void-only reversals)
--       - public.record_audit() is NO LONGER callable by authenticated (forge blocked)
--       - private.record_audit() is NOT callable by authenticated
--   * atomicity: a failed RPC leaves neither transaction nor audit row
--   * void-only reversal: original row preserved + audit written
--
-- Runs fully inside one transaction: all fixtures roll back.
-- ============================================================================

begin;

set local search_path = public, extensions;
create extension if not exists pgtap;

select plan(33);

-- ---------------------------------------------------------------------------
-- Fixtures
-- ---------------------------------------------------------------------------
insert into public.schools (id, name, slug, email_domain)
values ('00000000-0000-0000-0000-00000000f4ff', 'F4 School', 'f4-school', 'f4.invalid')
on conflict (id) do nothing;

insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at)
values
  ('00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'treasurer@f4.invalid', '', now()),
  ('00000000-0000-0000-0000-00000000f402', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'member@f4.invalid',    '', now())
on conflict (id) do nothing;

update public.profiles
set school_id = '00000000-0000-0000-0000-00000000f4ff', account_type = 'student'
where id in ('00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-00000000f402');

insert into public.clubs (id, school_id, name, type, commitment, founder_id, status)
values (
  '00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f4ff',
  'F4 Club', 'recreational', 'medium', '00000000-0000-0000-0000-00000000f401', 'approved'
);

insert into public.memberships (club_id, user_id, status, joined_at)
values
  ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 'active', now()),
  ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f402', 'active', now());

insert into public.leadership_roles (id, club_id, name, permissions, is_review_supervisor)
values (
  '00000000-0000-0000-0000-00000000f420', '00000000-0000-0000-0000-00000000f410',
  'Treasurer', array['manage_finances']::public.club_permission[], false
);

insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
values (
  '00000000-0000-0000-0000-00000000f420', '00000000-0000-0000-0000-00000000f410',
  '00000000-0000-0000-0000-00000000f401', '00000000-0000-0000-0000-00000000f401'
);

insert into public.transactions (club_id, created_by, type, amount, category, description, occurred_on)
values
  ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 'income',  100.00, 'Dues',     'f4-income',   current_date),
  ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 'expense',  50.00,  'Supplies', 'f4-expense',  current_date),
  ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 'expense',  30.00,  'Supplies', 'f4-voidable', current_date);

insert into public.dues (club_id, user_id, amount)
values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f402', 25.00);

-- Fixture: void the f4-expense row (all three void columns at once, the
-- only pattern validate_transaction_write accepts)
update public.transactions
set voided_at = now(), voided_by = '00000000-0000-0000-0000-00000000f401', void_reason = 'fixture void'
where description = 'f4-expense';

-- ===========================================================================
-- A. Unauthorized direct DML (ordinary member)
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f402"}', true);

select throws_ok(
  $$insert into public.transactions (club_id, created_by, type, amount, category)
    values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f402', 'expense', 5, 'Hack')$$,
  '42501', null,
  'FIND-04: member direct INSERT into transactions denied'
);

-- Member direct UPDATE/DELETE are silently filtered by RLS (0 rows affected)
update public.transactions set amount = 1 where description = 'f4-income';

reset role;

select is(
  (select amount from public.transactions where description = 'f4-income'),
  100.00,
  'FIND-04: member direct UPDATE affects 0 rows (RLS filters silently)'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f402"}', true);

delete from public.transactions where description = 'f4-income';

reset role;

select is(
  (select count(*)::integer from public.transactions where description = 'f4-income'),
  1,
  'FIND-04: member direct DELETE affects 0 rows (RLS filters silently)'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f402"}', true);

select throws_ok(
  $$insert into public.dues (club_id, user_id, amount)
    values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f402', 5)$$,
  '42501', null,
  'FIND-04: member direct INSERT into dues denied (row already exists in fixtures)'
);

reset role;

-- ===========================================================================
-- B. Business-rule validation (authorized treasurer, direct DML)
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

select throws_ok(
  $$insert into public.transactions (club_id, created_by, type, amount, category)
    values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 'expense', -5, 'X')$$,
  '23514', null,
  'FIND-04: direct INSERT with negative amount rejected'
);

select throws_ok(
  $$insert into public.transactions (club_id, created_by, type, amount, category)
    values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 'expense', 5, '')$$,
  '23514', null,
  'FIND-04: direct INSERT with empty category rejected'
);

select throws_ok(
  $$update public.transactions set amount = -1 where description = 'f4-income'$$,
  '23514', null,
  'FIND-04: direct UPDATE to negative amount rejected'
);

select throws_ok(
  $$update public.transactions set description = 'tampered'
    where description = 'f4-expense'$$,
  '42501', null,
  'FIND-04: voided transaction cannot be modified via direct UPDATE'
);

reset role;

-- ===========================================================================
-- C. AUDIT COVERAGE: authorized direct DML NOW WRITES AUDIT (via trigger)
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

-- Direct INSERT succeeds AND is audited by trigger
select lives_ok(
  $$insert into public.transactions (club_id, created_by, type, amount, category, description)
    values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401',
            'expense', 7, 'Direct', 'f4-direct-insert')$$,
  'FIND-04 FIXED: finance manager direct INSERT succeeds AND is audited'
);

reset role;

select is(
  (select count(*)::integer from public.audit_logs
   where object_type = 'transaction'
     and object_id = (select id from public.transactions where description = 'f4-direct-insert')),
  1,
  'FIND-04 FIXED: direct INSERT wrote exactly one audit row (transaction.created)'
);

select is(
  (select details->>'category' from public.audit_logs
   where object_id = (select id from public.transactions where description = 'f4-direct-insert')
     and action = 'transaction.created'),
  'Direct',
  'FIND-04 FIXED: audit row captures correct category'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

-- Direct UPDATE succeeds AND is audited by trigger
select lives_ok(
  $$update public.transactions set amount = 40 where description = 'f4-income'$$,
  'FIND-04 FIXED: finance manager direct UPDATE of amount succeeds AND is audited'
);

reset role;

select is(
  (select count(*)::integer from public.audit_logs
   where object_id = (select id from public.transactions where description = 'f4-income')
     and action = 'transaction.updated'),
  1,
  'FIND-04 FIXED: direct UPDATE wrote exactly one audit row (transaction.updated)'
);

select is(
  (select details->>'new_amount' from public.audit_logs
   where object_id = (select id from public.transactions where description = 'f4-income')
     and action = 'transaction.updated'),
  '40.00',
  'FIND-04 FIXED: audit row captures new_amount'
);

-- Direct DELETE is BLOCKED (void-only reversals) - silently cancelled, 0 rows affected
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

delete from public.transactions where description = 'f4-income';

reset role;

select is(
  (select count(*)::integer from public.transactions where description = 'f4-income'),
  1,
  'FIND-04 FIXED: direct DELETE blocked, transaction row preserved'
);

select is(
  (select count(*)::integer from public.audit_logs
   where object_type = 'transaction'
     and object_id = (select id from public.transactions where description = 'f4-income')
     and action = 'transaction.delete_attempted'),
  1,
  'FIND-04 FIXED: delete attempt wrote audit row (transaction.delete_attempted)'
);

-- ===========================================================================
-- D. Audit-log integrity: forge vectors BLOCKED
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f402"}', true);

select throws_ok(
  $$select public.record_audit('transaction.created', 'transaction',
       (select id from public.transactions where description = 'f4-expense'),
       '{"forged":true}'::jsonb)$$,
  '42501', null,
  'FIND-04 FIXED: public.record_audit no longer executable by authenticated (forge blocked)'
);

select throws_ok(
  $$select private.record_audit('transaction.created', 'transaction', null,
       '{"forged":"private"}'::jsonb)$$,
  '42501', null,
  'FIND-04 FIXED: private.record_audit not executable by authenticated (forge blocked)'
);

reset role;

select is(
  (select count(*)::integer from public.audit_logs
   where details ? 'forged'),
  0,
  'FIND-04 FIXED: no forged audit rows present'
);

-- ===========================================================================
-- E. RPC atomicity: a failed RPC leaves neither transaction nor audit
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f402"}', true);

select throws_ok(
  $$select public.add_transaction('00000000-0000-0000-0000-00000000f410', 'expense', 9, 'Nope')$$,
  '42501', null,
  'FIND-04: member cannot call add_transaction'
);

reset role;

select is(
  (select count(*)::integer from public.transactions
   where club_id = '00000000-0000-0000-0000-00000000f410' and category = 'Nope'),
  0,
  'FIND-04: failed RPC wrote no transaction'
);

select is(
  (select count(*)::integer from public.audit_logs
   where details->>'club_id' = '00000000-0000-0000-0000-00000000f410'
     and details->>'amount' = '9'),
  0,
  'FIND-04: failed RPC wrote no audit row (write+audit are atomic)'
);

-- Success path: RPC creates transaction, trigger writes audit
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

select lives_ok(
  $$select public.add_transaction('00000000-0000-0000-0000-00000000f410', 'expense', 75, 'RPC', 'f4-rpc-ok')$$,
  'FIND-04: treasurer add_transaction succeeds'
);

select throws_ok(
  $$select public.add_transaction('00000000-0000-0000-0000-00000000f410', 'expense', -5, 'RPC')$$,
  '23514', null,
  'FIND-04: add_transaction rejects non-positive amount'
);

reset role;

select is(
  (select count(*)::integer from public.audit_logs
   where action = 'transaction.created'
     and object_id = (select id from public.transactions where description = 'f4-rpc-ok')),
  1,
  'FIND-04: successful RPC wrote exactly one audit row via trigger (no duplicates)'
);

-- ===========================================================================
-- F. Void-only reversal: original preserved + audit written
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

select lives_ok(
  $$select public.void_transaction(
       (select id from public.transactions where description = 'f4-voidable'),
       'wrong amount')$$,
  'FIND-04: treasurer can void a transaction (V1 reversal path)'
);

reset role;

select is(
  (select voided_at is not null from public.transactions where description = 'f4-voidable'),
  true,
  'FIND-04: void preserves the original row (marked voided, not deleted)'
);

select is(
  (select count(*)::integer from public.audit_logs
   where action = 'transaction.voided'
     and object_id = (select id from public.transactions where description = 'f4-voidable')),
  1,
  'FIND-04: void wrote exactly one transaction.voided audit row'
);

select is(
  (select count(*)::integer from public.audit_logs
   where action = 'transaction.created'
     and details->>'category' = 'Void'
     and details->>'description' like 'Void of transaction ' || (select id::text from public.transactions where description = 'f4-voidable') || '%'),
  1,
  'FIND-04: void wrote exactly one offsetting transaction.created audit row (category=Void)'
);

-- ===========================================================================
-- G. Dues write guards
-- ===========================================================================

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000f401"}', true);

select throws_ok(
  $$update public.dues set status = 'paid'
    where club_id = '00000000-0000-0000-0000-00000000f410'
      and user_id = '00000000-0000-0000-0000-00000000f402'$$,
  '42501', null,
  'FIND-04: direct dues status change to paid rejected (reserve to mark_dues_paid)'
);

select throws_ok(
  $$update public.dues set paid_at = now()
    where club_id = '00000000-0000-0000-0000-00000000f410'
      and user_id = '00000000-0000-0000-0000-00000000f402'$$,
  '42501', null,
  'FIND-04: direct manipulation of dues payment columns rejected'
);

select lives_ok(
  $$insert into public.dues (club_id, user_id, amount)
    values ('00000000-0000-0000-0000-00000000f410', '00000000-0000-0000-0000-00000000f401', 10)$$,
  'FIND-04: dues creation via direct INSERT works (sanctioned path)'
);

reset role;

select is(
  (select count(*)::integer from public.audit_logs
   where object_type = 'dues'
     and object_id = (select id from public.dues
                      where club_id = '00000000-0000-0000-0000-00000000f410'
                        and user_id = '00000000-0000-0000-0000-00000000f401')),
  0,
  'FIND-04 (design fact): dues CREATION writes no audit (payment via RPC is audited)'
);

select * from finish();
rollback;