-- ============================================================================
-- Clubset :: 2026-12-13 -- void offset and dues idempotency fixes
--
-- FIND-08: void_transaction() can void an already-voided transaction
--   (void offsets can be voided again). Need guard against repeat voids.
-- FIND-10: mark_dues_paid() is not idempotent -- two calls create two
--   income transactions.
--
-- Fixes:
--   * void_transaction: add WHERE voided_at IS NULL guard
--   * mark_dues_paid: add status check to prevent duplicate income transactions
--
-- ROLLBACK
--   Restore functions from 20261128000001_void_transaction.sql and
--   20260101000005_finances.sql
-- ============================================================================

begin;

-- ============================================================================
-- 1. void_transaction: prevent voiding already-voided transactions
-- ============================================================================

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
  -- An income of $50 is offset by an expense of $50, and vice versa.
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

  -- Audit entries for both actions.
  perform private.record_audit(
    'transaction.voided', 'transaction', target_tx,
    jsonb_build_object(
      'club_id', target_club,
      'reason', trim(reason),
      'voided_by', auth.uid(),
      'offset_transaction_id', offset_tx.id
    )
  );

  perform private.record_audit(
    'transaction.created', 'transaction', offset_tx.id,
    jsonb_build_object(
      'club_id', target_club,
      'type', case when target_type = 'income' then 'expense' else 'income' end,
      'amount', target_amount,
      'category', 'Void',
      'voids_transaction_id', target_tx,
      'reason', trim(reason)
    )
  );

  -- Return the voided original transaction.
  select * into result from public.transactions where id = target_tx;
  return result;
end;
$$;

comment on function public.void_transaction(uuid, text) is
  'Voids a transaction by marking it voided and creating an offsetting transaction. SECURITY INVOKER: requires manage_finances or is_club_admin on the target club. Prevents double-voiding with already_voided check. Preserves the original record and audit history.';

-- ============================================================================
-- 2. mark_dues_paid: make idempotent
-- ============================================================================

create or replace function public.mark_dues_paid(target_dues uuid)
returns public.dues
language plpgsql
security invoker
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

  if not (
    public.has_club_permission(target_club, 'manage_finances')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to manage funds'
      using errcode = '42501';
  end if;

  -- Mark the dues as paid.
  update public.dues
  set status = 'paid',
      paid_at = now(),
      marked_paid_by = auth.uid(),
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

  -- Audit entries.
  perform private.record_audit(
    'dues.paid', 'dues', target_dues,
    jsonb_build_object(
      'club_id', target_club,
      'amount', target_amount,
      'income_transaction_id', income_tx.id,
      'paid_by', auth.uid()
    )
  );

  perform private.record_audit(
    'transaction.created', 'transaction', income_tx.id,
    jsonb_build_object(
      'club_id', target_club,
      'type', 'income',
      'amount', target_amount,
      'category', 'Dues Payment',
      'pays_dues_id', target_dues
    )
  );

  return updated_dues;
end;
$$;

comment on function public.mark_dues_paid(uuid) is
  'Marks dues as paid and records income transaction. Idempotent: if already paid, returns existing record without creating duplicate income. SECURITY INVOKER: requires manage_finances or is_club_admin.';

commit;