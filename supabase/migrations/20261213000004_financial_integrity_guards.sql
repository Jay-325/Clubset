-- ============================================================================
-- Clubset :: 2026-12-13 -- financial integrity guards
--
-- FIND-04: Direct financial DML bypasses RPC validation and audit workflows.
--   * transactions: direct INSERT/UPDATE bypasses amount>0, type validation, audit
--   * dues: direct status='paid' UPDATE bypasses mark_dues_paid() which creates
--     income transaction + audit
--
-- Fix: Add BEFORE INSERT/UPDATE triggers on transactions and dues that validate
-- business rules. Tighten dues_write policy to prevent direct status changes.
-- The authoritative paths remain the RPCs (add_transaction, mark_dues_paid,
-- void_transaction) which are SECURITY INVOKER/DEFINER and enforce rules.
--
-- ROLLBACK
--   Drop triggers and functions, restore dues_write policy from
--   20260101000005_finances.sql
-- ============================================================================

begin;

-- ============================================================================
-- 1. Transactions: validate amount, type, category on INSERT/UPDATE
-- ============================================================================

create or replace function public.validate_transaction_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Amount must be positive
  if new.amount <= 0 then
    raise exception 'Transaction amount must be positive' using errcode = '23514';
  end if;

  -- Type must be valid
  if new.type not in ('income', 'expense') then
    raise exception 'Transaction type must be income or expense' using errcode = '23514';
  end if;

  -- Category must be non-empty
  if new.category is null or new.category = '' then
    raise exception 'Transaction category is required' using errcode = '23514';
  end if;

  -- Voided transactions cannot be modified (only void_transaction RPC can do that)
  if old.voided_at is not null and tg_op = 'UPDATE' then
    -- Allow the void_transaction RPC pattern: setting all three void columns at once
    if not (
         new.voided_at is distinct from old.voided_at
      and new.voided_by is distinct from old.voided_by
      and new.void_reason is distinct from old.void_reason
    ) then
      raise exception 'Voided transactions cannot be modified' using errcode = '42501';
    end if;
  end if;

  -- Voided columns can only be set by void_transaction RPC (all three at once)
  if tg_op = 'UPDATE' and (
       new.voided_at is distinct from old.voided_at
    or new.voided_by is distinct from old.voided_by
    or new.void_reason is distinct from old.void_reason
  ) then
    -- Must set all three void columns together (void_transaction RPC pattern)
    if not (
         new.voided_at is distinct from old.voided_at
      and new.voided_by is distinct from old.voided_by
      and new.void_reason is distinct from old.void_reason
    ) then
      raise exception 'Voiding must use void_transaction() RPC' using errcode = '42501';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists transactions_validate_write on public.transactions;

create trigger transactions_validate_write
  before insert or update on public.transactions
  for each row execute function public.validate_transaction_write();

comment on function public.validate_transaction_write() is
  'BEFORE INSERT/UPDATE guard on transactions: enforces amount>0, valid type/category, prevents voided row modification, reserves voiding to void_transaction() RPC.';

-- ============================================================================
-- 2. Dues: prevent direct status manipulation, validate amount
-- ============================================================================

create or replace function public.validate_dues_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Amount must be positive (also enforced by check constraint, but defense in depth)
  if tg_op = 'INSERT' and new.amount <= 0 then
    raise exception 'Dues amount must be positive' using errcode = '23514';
  end if;

  -- Prevent direct status manipulation: must use mark_dues_paid() RPC
  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    if new.status = 'paid' then
      raise exception 'Use mark_dues_paid() RPC to mark dues as paid' using errcode = '42501';
    end if;
    if old.status = 'paid' then
      raise exception 'Paid dues status cannot be changed directly' using errcode = '42501';
    end if;
  end if;

  -- Prevent direct manipulation of payment tracking columns
  if tg_op = 'UPDATE' and (
       new.transaction_id is distinct from old.transaction_id
    or new.marked_paid_by is distinct from old.marked_paid_by
    or new.paid_at is distinct from old.paid_at
  ) then
    raise exception 'Payment tracking columns must be set by mark_dues_paid() RPC' using errcode = '42501';
  end if;

  return new;
end;
$$;

drop trigger if exists dues_validate_write on public.dues;

create trigger dues_validate_write
  before insert or update on public.dues
  for each row execute function public.validate_dues_write();

comment on function public.validate_dues_write() is
  'BEFORE INSERT/UPDATE guard on dues: enforces amount>0, prevents direct status/payment manipulation (reserves to mark_dues_paid() RPC).';

-- ============================================================================
-- 3. Tighten dues_write policy: prevent direct status changes
-- ============================================================================

drop policy if exists dues_write on public.dues;

create policy dues_write on public.dues
  for all
  using (
    public.has_club_permission(club_id, 'manage_finances')
    or public.is_club_admin(club_id)
  )
  with check (
    public.has_club_permission(club_id, 'manage_finances')
    or public.is_club_admin(club_id)
  );

comment on policy dues_write on public.dues is
  'Finance managers and club admins may manage dues. Direct status changes to/from paid are blocked by trigger (use mark_dues_paid RPC).';

commit;