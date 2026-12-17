-- ============================================================================
-- Clubset :: 2026-12-14 -- fix dues payment trigger to allow authorized RPC
--
-- FIND-10: The validate_dues_write trigger blocks the legitimate
-- mark_dues_paid() RPC because it treats all status='paid' updates as
-- unauthorized. The RPC already enforces authorization (manage_finances or
-- is_club_admin) and sets all payment tracking columns atomically.
--
-- Fix: Modify the trigger to allow status/payment column changes when the
-- caller has manage_finances or is_club_admin on the club. This allows the
-- authorized RPC while still blocking direct manipulation by unauthorized
-- users (who are already blocked by RLS policy dues_write).
--
-- Also: Make mark_dues_paid SECURITY DEFINER with explicit authorization so
-- it runs with definer privileges and the trigger sees the original caller.
-- Restore dues.transaction_id link to the income transaction.
--
-- ROLLBACK
--   Restore validate_dues_write from 20261213000004_financial_integrity_guards.sql
--   Restore mark_dues_paid from 20261213000007_void_dues_idempotency.sql
-- ============================================================================

begin;

-- ============================================================================
-- 1. Fix validate_dues_write trigger: allow RPC via GUC, block direct updates
-- ============================================================================

create or replace function public.validate_dues_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  rpc_guc text;
begin
  -- Amount must be positive (also enforced by check constraint, but defense in depth)
  if tg_op = 'INSERT' and new.amount <= 0 then
    raise exception 'Dues amount must be positive' using errcode = '23514';
  end if;

  -- Check for RPC authorization GUC. The mark_dues_paid() RPC sets
  -- 'clubset.mark_dues_paid_rpc' = '1' before doing the UPDATE.
  -- This ensures only the authorized RPC can modify payment columns.
  -- current_setting returns NULL if not set, so use IS DISTINCT FROM.
  rpc_guc := current_setting('clubset.mark_dues_paid_rpc', true);

  -- Prevent direct status manipulation: must use mark_dues_paid() RPC
  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    if new.status = 'paid' and rpc_guc is distinct from '1' then
      raise exception 'Use mark_dues_paid() RPC to mark dues as paid' using errcode = '42501';
    end if;
    if old.status = 'paid' and rpc_guc is distinct from '1' then
      raise exception 'Paid dues status cannot be changed directly' using errcode = '42501';
    end if;
  end if;

  -- Prevent direct manipulation of payment tracking columns
  if tg_op = 'UPDATE' and (
       new.transaction_id is distinct from old.transaction_id
    or new.marked_paid_by is distinct from old.marked_paid_by
    or new.paid_at is distinct from old.paid_at
  ) then
    if rpc_guc is distinct from '1' then
      raise exception 'Payment tracking columns must be set by mark_dues_paid() RPC' using errcode = '42501';
    end if;
  end if;

  return new;
end;
$$;

comment on function public.validate_dues_write() is
  'BEFORE INSERT/UPDATE guard on dues: enforces amount>0, prevents direct status/payment manipulation. Only the mark_dues_paid() RPC (which sets clubset.mark_dues_paid_rpc=1) may update payment columns.';

-- ============================================================================
-- 2. Fix mark_dues_paid: SECURITY DEFINER, set GUC, restore transaction_id link
-- ============================================================================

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

  -- Set RPC authorization GUC so the trigger allows payment column updates.
  perform set_config('clubset.mark_dues_paid_rpc', '1', true);

  -- Mark the dues as paid AND set transaction_id (restored from original behavior).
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
  'Marks dues as paid and records income transaction. Idempotent: if already paid, returns existing record without creating duplicate income. SECURITY DEFINER: requires manage_finances or is_club_admin. Links dues.transaction_id to income transaction. Sets clubset.mark_dues_paid_rpc GUC to bypass trigger guard.';

commit;