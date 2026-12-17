-- ============================================================================
-- Clubset :: 2026-12-13 -- fix rate limiter counter bug
--
-- FIND-06: The check_rate_limit function uses count(*) which returns 0 or 1
-- (due to unique (key, operation) constraint) instead of the stored count
-- column. The rate limiter never reaches its configured limits.
--
-- Fix: Change count(*) to coalesce(count, 0) to read the stored counter.
-- Also verify client passes config.perIp correctly (already correct).
--
-- ROLLBACK
--   Restore function from 20261107000000_add_auth_rate_limiting.sql
-- ============================================================================

begin;

create or replace function public.check_rate_limit(
  p_key text,
  p_operation text,
  p_limit int,
  p_window_seconds int
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now timestamptz := now();
  v_window_start timestamptz := now() - (p_window_seconds || ' seconds')::interval;
  v_count int;
begin
  -- Reject empty keys early: no table access for junk input.
  if p_key is null or trim(p_key) = '' then
    return false;
  end if;

  -- Normalize: callers pass lowercase/trimmed identifiers already; be defensive.
  p_key := lower(btrim(p_key));
  if p_key = '' then
    return false;
  end if;

  -- Remove entries that have fallen out of every possible future window.
  -- (Best-effort cleanup keeps the table small without a separate job.)
  delete from public.rate_limits
  where window_start < v_window_start;

  -- Read the stored counter (not count(*) which is 0/1 due to unique constraint)
  select coalesce(count, 0) into v_count
  from public.rate_limits
  where key = p_key
    and operation = p_operation
    and window_start >= v_window_start;

  if v_count >= p_limit then
    return false;
  end if;

  -- Insert or increment the counter for this window.
  insert into public.rate_limits (key, operation, count, window_start, updated_at)
  values (p_key, p_operation, 1, v_now, v_now)
  on conflict (key, operation) do update
  set count = public.rate_limits.count + 1,
      updated_at = v_now
  where public.rate_limits.key = p_key
    and public.rate_limits.operation = p_operation;

  return true;
end;
$$;

comment on function public.check_rate_limit(text, text, int, int) is
  'Atomic rate-limit check-and-increment. Returns true if allowed, false if limit exceeded. Reads stored count column (not count(*)) to correctly enforce limits.';

commit;