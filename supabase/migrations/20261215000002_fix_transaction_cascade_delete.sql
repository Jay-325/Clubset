-- ============================================================================
-- Clubset :: 2026-12-15 -- fix transaction cascade delete for club cleanup
--
-- Defect C: transactions_block_delete trigger unconditionally returns NULL,
--           blocking ALL deletes including cascade deletes from club deletion.
--           This breaks test cleanup (and any legitimate club/account deletion).
--
-- Fix: Allow the delete when the parent club no longer exists (i.e., cascade
--      delete from club deletion). Block direct deletes when club still exists.
--      This preserves financial immutability for users while allowing
--      administrative cleanup of clubs containing financial history.
--
-- ROLLBACK:
--   Restore transactions_block_delete from 20261214000003_fix_financial_audit_integrity.sql
-- ============================================================================

begin;

create or replace function public.transactions_block_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- If the club no longer exists, this is a cascade delete from club deletion.
  -- Allow it to proceed without blocking (return old to continue the delete).
  if not exists (select 1 from public.clubs where id = old.club_id) then
    return old;
  end if;

  -- Direct delete attempt on a transaction belonging to an existing club.
  -- Audit the attempt, then block by returning NULL (cancels delete without
  -- raising exception, so audit persists).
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
  return null;
end;
$$;

comment on function public.transactions_block_delete() is
  'BEFORE DELETE guard on transactions: blocks direct DELETE by users (returns NULL, audits attempt). Allows cascade DELETE when parent club is deleted (club no longer exists).';

commit;