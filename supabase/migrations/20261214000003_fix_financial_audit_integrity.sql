-- ============================================================================
-- Clubset :: 2026-12-14 -- enforce financial audit integrity (FIND-04)
--
-- FIND-04: Direct financial DML bypasses audit; authenticated users can forge
-- audit entries via public.record_audit() and private.record_audit().
--
-- Fix:
-- 1. Add AFTER INSERT/UPDATE/DELETE trigger on transactions that calls
--    private.record_audit with before/after state. This ensures EVERY
--    transaction change is audited, regardless of path (RPC or direct).
-- 2. Block DELETE on transactions via BEFORE DELETE trigger (V1 is void-only;
--    use void_transaction RPC for reversals).
-- 3. Revoke execute on public.record_audit from authenticated (forge vector).
--    private.record_audit remains callable only by SECURITY DEFINER functions
--    (add_transaction, void_transaction, mark_dues_paid) and postgres.
-- 4. Remove inline perform private.record_audit calls from RPCs to avoid
--    duplicate audit events (the trigger handles it).
--
-- ROLLBACK
--   Drop transactions_audit trigger and transactions_block_delete trigger
--   Restore public.record_audit grant to authenticated
--   Restore inline audit calls in add_transaction, void_transaction, mark_dues_paid
-- ============================================================================

begin;

-- ============================================================================
-- 1. Block DELETE on transactions (void-only reversals) AND audit attempt
--    Returns NULL to cancel DELETE without aborting transaction, so audit persists.
-- ============================================================================

create or replace function public.transactions_block_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Audit the delete attempt before blocking
  perform private.record_audit(
    'transaction.delete_attempted', 'transaction', old.id,
    jsonb_build_object(
      'club_id', old.club_id,
      'type', old.type,
      'amount', old.amount,
      'category', old.category,
      'deleted_by', auth.uid()
    )
  );
  -- Return NULL to cancel the DELETE for this row without raising an exception.
  -- This prevents transaction abort so the audit record persists.
  return null;
end;
$$;

drop trigger if exists transactions_block_delete on public.transactions;

create trigger transactions_block_delete
  before delete on public.transactions
  for each row execute function public.transactions_block_delete();

comment on function public.transactions_block_delete() is
  'BEFORE DELETE guard on transactions: cancels direct DELETE (returns NULL), audits attempt; use void_transaction() RPC for void-only reversals. No exception raised so audit persists.';

-- ============================================================================
-- 2. Centralized audit trigger on transactions (INSERT/UPDATE only)
-- ============================================================================

create or replace function public.transactions_audit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action text;
  v_details jsonb;
begin
  -- Determine action and build details
  if tg_op = 'INSERT' then
    v_action := 'transaction.created';
    v_details := jsonb_build_object(
      'club_id', new.club_id,
      'type', new.type,
      'amount', new.amount,
      'category', new.category,
      'description', new.description,
      'occurred_on', new.occurred_on,
      'created_by', new.created_by
    );
    perform private.record_audit(v_action, 'transaction', new.id, v_details);

  elsif tg_op = 'UPDATE' then
    -- Check if this is a void operation (all three void columns set)
    if new.voided_at is distinct from old.voided_at
       and new.voided_by is distinct from old.voided_by
       and new.void_reason is distinct from old.void_reason then
      v_action := 'transaction.voided';
      v_details := jsonb_build_object(
        'club_id', new.club_id,
        'reason', new.void_reason,
        'voided_by', new.voided_by,
        'original_type', old.type,
        'original_amount', old.amount,
        'original_category', old.category
      );
      perform private.record_audit(v_action, 'transaction', new.id, v_details);

      -- Also audit the offsetting transaction that void_transaction creates
      -- (that will fire its own INSERT trigger)
    else
      -- Regular update (amount, category, description, etc.)
      v_action := 'transaction.updated';
      v_details := jsonb_build_object(
        'club_id', new.club_id,
        'old_type', old.type,
        'new_type', new.type,
        'old_amount', old.amount,
        'new_amount', new.amount,
        'old_category', old.category,
        'new_category', new.category,
        'old_description', old.description,
        'new_description', new.description,
        'updated_by', auth.uid()
      );
      perform private.record_audit(v_action, 'transaction', new.id, v_details);
    end if;
  end if;

  return null; -- AFTER trigger, return value ignored
end;
$$;

drop trigger if exists transactions_audit on public.transactions;

create trigger transactions_audit
  after insert or update or delete on public.transactions
  for each row execute function public.transactions_audit();

comment on function public.transactions_audit() is
  'AFTER INSERT/UPDATE/DELETE trigger on transactions: writes audit log via private.record_audit. Captures created, updated, voided, and delete-attempted events.';

-- ============================================================================
-- 3. Revoke public.record_audit AND private.record_audit from authenticated
-- ============================================================================

revoke execute on function public.record_audit(text, text, uuid, jsonb) from authenticated;
revoke execute on function private.record_audit(text, text, uuid, jsonb) from authenticated;

comment on function public.record_audit(text, text, uuid, jsonb) is
  'DEPRECATED: Audit logging via private.record_audit only. Revoked from authenticated to prevent forgery. Kept for any legacy SECURITY DEFINER callers.';

comment on function private.record_audit(text, text, uuid, jsonb) is
  'Internal audit writer. Revoked from authenticated to prevent forgery. Callable only by SECURITY DEFINER functions (add_transaction, void_transaction, mark_dues_paid) and postgres/service_role.';

-- ============================================================================
-- 4. Remove inline audit calls from RPCs (trigger handles it)
-- ============================================================================

-- 4a. add_transaction: remove inline audit
create or replace function public.add_transaction(target_club uuid, tx_type transaction_type, amount numeric, category text, description text DEFAULT ''::text, occurred_on date DEFAULT CURRENT_DATE)
returns transactions
language plpgsql
security invoker
set search_path = public
as $$
declare
  result public.transactions;
begin
  if not (
    public.has_club_permission(target_club, 'manage_finances')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to manage funds'
      using errcode = '42501';
  end if;

  if amount <= 0 then
    raise exception 'Amount must be greater than zero' using errcode = '23514';
  end if;

  insert into public.transactions (
    club_id, created_by, type, amount, category, description, occurred_on
  )
  values (
    target_club, auth.uid(), tx_type, amount, category, description,
    coalesce(occurred_on, current_date)
  )
  returning * into result;

  -- Audit is now handled by transactions_audit trigger
  return result;
end;
$$;

comment on function public.add_transaction(uuid, transaction_type, numeric, text, text, date) is
  'Creates a transaction. SECURITY INVOKER: requires manage_finances or is_club_admin. Audit handled by transactions_audit trigger.';

-- 4b. void_transaction: remove inline audit calls
create or replace function public.void_transaction(
  target_tx uuid,
  reason text
)
returns public.transactions
language plpgsql
security invoker
set search_path = public
as $$
declare
  target_club uuid;
  target_type public.transaction_type;
  target_amount numeric;
  already_voided timestamptz;
  offset_tx public.transactions;
  result public.transactions;
begin
  -- Load the target transaction and verify it exists in this club.
  select t.club_id, t.type, t.amount, t.voided_at
  into target_club, target_type, target_amount, already_voided
  from public.transactions t
  where t.id = target_tx;

  if target_club is null then
    raise exception 'Transaction not found' using errcode = 'P0002';
  end if;

  -- Authorization: manage_finances or club administrator on the target club.
  if not (
    public.has_club_permission(target_club, 'manage_finances')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to manage funds'
      using errcode = '42501';
  end if;

  -- Guard: refuse to void an already-voided transaction (prevents duplicate voids).
  if already_voided is not null then
    raise exception 'Transaction is already voided' using errcode = '23514';
  end if;

  -- Validate the reason is non-empty.
  if coalesce(trim(reason), '') = '' then
    raise exception 'A reason is required to void a transaction' using errcode = '23514';
  end if;

  -- Mark the original transaction as voided.
  update public.transactions
  set voided_at = now(),
      voided_by = auth.uid(),
      void_reason = trim(reason),
      updated_at = now()
  where id = target_tx;

  -- Create an offsetting transaction so the balance stays correct.
  insert into public.transactions (
    club_id, created_by, type, amount, category, description, occurred_on
  )
  values (
    target_club,
    auth.uid(),
    case when target_type = 'income' then 'expense' else 'income' end::public.transaction_type,
    target_amount,
    'Void',
    'Void of transaction ' || target_tx::text || ': ' || trim(reason),
    current_date
  )
  returning * into offset_tx;

  -- Audit is now handled by transactions_audit trigger (both the void UPDATE
  -- and the offsetting INSERT will fire the trigger)
  -- Return the voided original transaction.
  select * into result from public.transactions where id = target_tx;
  return result;
end;
$$;

comment on function public.void_transaction(uuid, text) is
  'Voids a transaction by marking it voided and creating an offsetting transaction. SECURITY INVOKER: requires manage_finances or is_club_admin. Prevents double-voiding. Audit handled by transactions_audit trigger.';

-- 4c. mark_dues_paid: remove inline audit calls (keep GUC for trigger guard)
create or replace function public.mark_dues_paid(target_dues uuid)
returns public.dues
language plpgsql
security definer
set search_path = public
as $$
declare
  target_club uuid;
  target_amount numeric;
  target_status public.dues_status;
  income_tx public.transactions;
  updated_dues public.dues;
begin
  select d.club_id, d.amount, d.status
  into target_club, target_amount, target_status
  from public.dues d
  where d.id = target_dues;

  if target_club is null then
    raise exception 'Dues record not found' using errcode = 'P0002';
  end if;

  -- Idempotency: if already paid, return the existing record without creating
  -- another income transaction.
  if target_status = 'paid' then
    select * into updated_dues from public.dues where id = target_dues;
    return updated_dues;
  end if;

  -- Authorization: manage_finances or club administrator on the target club.
  if not (
    public.has_club_permission(target_club, 'manage_finances')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to manage funds'
      using errcode = '42501';
  end if;

  if target_amount <= 0 then
    raise exception 'This dues record has no amount set' using errcode = '23514';
  end if;

  -- Set RPC authorization GUC so the validate_dues_write trigger allows payment column updates.
  perform set_config('clubset.mark_dues_paid_rpc', '1', true);

  -- Mark the dues as paid AND set transaction_id.
  update public.dues
  set status = 'paid',
      paid_at = now(),
      marked_paid_by = auth.uid(),
      transaction_id = null,  -- will be set after income_tx is created
      updated_at = now()
  where id = target_dues
  returning * into updated_dues;

  -- Create income transaction for the payment.
  insert into public.transactions (
    club_id, created_by, type, amount, category, description, occurred_on
  )
  values (
    target_club,
    auth.uid(),
    'income',
    target_amount,
    'Dues Payment',
    'Dues payment for ' || target_dues::text,
    current_date
  )
  returning * into income_tx;

  -- Now update dues with the transaction_id link.
  update public.dues
  set transaction_id = income_tx.id,
      updated_at = now()
  where id = target_dues
  returning * into updated_dues;

  -- Audit is now handled by transactions_audit trigger (for the income transaction)
  -- and we still audit the dues.paid event here since there's no dues trigger yet
  perform private.record_audit(
    'dues.paid', 'dues', target_dues,
    jsonb_build_object(
      'club_id', target_club,
      'amount', target_amount,
      'income_transaction_id', income_tx.id,
      'paid_by', auth.uid()
    )
  );

  return updated_dues;
end;
$$;

comment on function public.mark_dues_paid(uuid) is
  'Marks dues as paid and records income transaction. Idempotent: if already paid, returns existing record without creating duplicate income. SECURITY DEFINER: requires manage_finances or is_club_admin. Links dues.transaction_id to income transaction. Audit for income transaction handled by transactions_audit trigger; dues.paid audit remains here.';

commit;