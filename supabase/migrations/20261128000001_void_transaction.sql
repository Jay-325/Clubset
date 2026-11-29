-- ============================================================================
-- Clubset :: 2026-11-28 -- void transactions with audit trail
--
-- PRD 44: financial correction must never destroy history. Voiding a
-- transaction marks it voided (preserving the original row and its audit
-- entries) and creates an offsetting transaction so the club balance stays
-- accurate. Only users with manage_finances or club administrator privileges
-- may void.
--
-- Columns added:
--   voided_at    -- when the transaction was voided (null = active)
--   voided_by    -- profile who performed the void
--   void_reason  -- user-supplied reason for the void
--
-- RPC: void_transaction(target_tx uuid, reason text)
--   SECURITY INVOKER: authorization re-checked server-side, never by UI alone.
--   Checks manage_finances or is_club_admin on the target club.
--   Refuses to void an already-voided transaction (prevents duplicates).
--   Creates an offsetting transaction (opposite type, same amount) so the
--   club_finances view balance stays correct without touching the original.
--   Writes audit entries for both the void and the offsetting transaction.
--
-- ROLLBACK
--   Drop the void_transaction() function and the three new columns.
--   Voided transactions remain marked but can be un-voided by clearing the
--   columns manually; offsetting transactions are not removed automatically.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. Add void-tracking columns to transactions
-- ---------------------------------------------------------------------------

alter table public.transactions
  add column if not exists voided_at timestamptz,
  add column if not exists voided_by uuid references public.profiles (id) on delete set null,
  add column if not exists void_reason text;

-- ---------------------------------------------------------------------------
-- 2. void_transaction() RPC
-- ---------------------------------------------------------------------------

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

  -- Refuse to void an already-voided transaction (prevents duplicates).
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
  'Voids a transaction by marking it voided and creating an offsetting transaction. SECURITY INVOKER: requires manage_finances or is_club_admin on the target club. Preserves the original record and audit history.';

-- ---------------------------------------------------------------------------
-- 3. RLS: voided columns are updatable by the same leaders who can write
--    transactions (the existing transactions_update_leader policy already
--    covers UPDATE for manage_finances / is_club_admin). No new policy needed.
-- ---------------------------------------------------------------------------

commit;