-- ============================================================================
-- Clubset :: FIND-06 :: auth rate limiter counter (pgTAP)
--
-- check_rate_limit() is SECURITY DEFINER and granted only to
-- postgres/service_role BY DESIGN: the app calls it through the server-side
-- service-role client (src/lib/security/auth-rate-limit.functions.ts), never
-- from the browser. Calls below run as service_role to exercise that path.
--
-- Verifies:
--   * the stored counter increments 1..limit and the limit is enforced
--   * per-key (IP) and per-operation buckets are independent
--   * empty keys are rejected
--   * an expired window is discarded and replaced with a fresh counter
--
-- CONCURRENCY: NOT COVERED. The function does SELECT-then-UPSERT; two
-- concurrent calls can both read below the limit before either increments.
-- Proving that needs two sessions (see handoff report).
--
-- Runs fully inside one transaction: all rows roll back.
-- ============================================================================

begin;

set local search_path = public, extensions;
create extension if not exists pgtap;

select plan(10);

-- Fixture: an expired window holding a stale high count
insert into public.rate_limits (key, operation, count, window_start, updated_at)
values ('f6-expired', 'login', 999, now() - interval '120 seconds', now() - interval '120 seconds');

-- ---------------------------------------------------------------------------
-- A. Counter increments and limit enforcement (limit = 3)
-- ---------------------------------------------------------------------------
set local role service_role;

select is(
  public.check_rate_limit('f6-key1', 'login', 3, 60),
  true,
  'FIND-06: 1st call under the limit is allowed'
);

select is(
  public.check_rate_limit('f6-key1', 'login', 3, 60),
  true,
  'FIND-06: 2nd call under the limit is allowed'
);

select is(
  public.check_rate_limit('f6-key1', 'login', 3, 60),
  true,
  'FIND-06: 3rd call (at the limit) is allowed'
);

select is(
  public.check_rate_limit('f6-key1', 'login', 3, 60),
  false,
  'FIND-06: 4th call over the limit is blocked'
);

reset role;

select is(
  (select count from public.rate_limits where key = 'f6-key1' and operation = 'login'),
  3,
  'FIND-06: stored counter reads 3 (not incremented past a blocked call)'
);

-- ---------------------------------------------------------------------------
-- B. Bucket isolation
-- ---------------------------------------------------------------------------
set local role service_role;

select is(
  public.check_rate_limit('f6-key2', 'login', 3, 60),
  true,
  'FIND-06: a different key (IP) has an independent bucket'
);

select is(
  public.check_rate_limit('f6-key1', 'signup', 3, 60),
  true,
  'FIND-06: a different operation has an independent bucket'
);

select is(
  public.check_rate_limit('', 'login', 3, 60),
  false,
  'FIND-06: an empty key is rejected'
);

-- ---------------------------------------------------------------------------
-- C. Window expiry resets the counter
-- ---------------------------------------------------------------------------
select is(
  public.check_rate_limit('f6-expired', 'login', 1, 60),
  true,
  'FIND-06: an expired window is ignored (stale count 999 does not block)'
);

select is(
  (select count(*)::integer from public.rate_limits where key = 'f6-expired'),
  1,
  'FIND-06: the expired row is replaced by a single fresh row'
);

reset role;

select * from finish();
rollback;
