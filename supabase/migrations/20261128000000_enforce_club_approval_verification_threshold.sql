-- ============================================================================
-- Clubset :: 2026-11-28 -- enforce the three-student verification threshold on
-- administrator club approval
--
-- F-04 / security finding: review_club() is the authoritative administrator
-- approval function, but its approve branch checked only that the founder is a
-- current student -- it never verified that the club has three distinct student
-- verifications. guard_club_status_change() bypasses for administrators (and for
-- current_user = postgres, which is the SECURITY DEFINER owner of review_club),
-- so an administrator could approve a club with zero, one or two verifications.
--
-- Enforce the threshold inside review_club() itself, so approval is
-- fail-closed independent of how the club reached
-- awaiting_administrator_verification.
--
--   approved, entering 'approved' for the first time
--     * founder must be a current student (existing, kept first),
--     * NEW: student_verification_count(target_club) >= 3, else fail closed.
--
-- Administrator authorization (is_administrator()), SECURITY DEFINER,
-- set search_path = public, and the existing grants are all preserved.
--
-- ROLLBACK
--   Recreate review_club() from 20261117000100_provision_and_revoke_founder_on_club_decision.sql.
--   Rows already provisioned are not undone automatically.
-- ============================================================================

begin;

create or replace function public.review_club(
  target_club uuid,
  approved boolean,
  note text default null
)
returns public.clubs
language plpgsql
security definer
set search_path = public
as $$
declare
  updated_club public.clubs;
  previous_status public.club_status;
  founder uuid;
  president public.leadership_roles;
begin
  if not public.is_administrator() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;

  -- Lock the club so two administrators cannot provision twice.
  select c.status, c.founder_id into previous_status, founder
  from public.clubs c
  where c.id = target_club
    and c.school_id = public.current_school_id()
  for update;

  if previous_status is null then
    raise exception 'Club not found in your school' using errcode = 'P0002';
  end if;

  update public.clubs
  set status = case when approved
                    then 'approved'::public.club_status
                    else 'rejected'::public.club_status
               end
  where id = target_club
  returning * into updated_club;

  -- ---------------------------------------------------------------- approve --
  if approved and previous_status is distinct from 'approved' then
    if founder is null
       or not exists (
         select 1 from public.profiles p
         where p.id = founder and p.account_type = 'student'
       ) then
      raise exception 'Club founder must be a current student' using errcode = '23514';
    end if;

    -- Three distinct student verifications are required before a club can be
    -- approved. This is enforced here (in the approval function) because the
    -- status-change guard deliberately lets administrators through.
    if public.student_verification_count(target_club) < 3 then
      raise exception 'Club requires three distinct student verifications before approval'
        using errcode = '23514';
    end if;

    insert into public.memberships (club_id, user_id, status, joined_at)
    values (target_club, founder, 'active', now())
    on conflict (user_id, club_id) do update
      set status = 'active',
          joined_at = coalesce(public.memberships.joined_at, now());

    select * into president
    from public.leadership_roles
    where club_id = target_club and name = 'President';

    if president.id is null then
      insert into public.leadership_roles (
        club_id, name, description, permissions, is_review_supervisor, sort_order
      )
      values (
        target_club,
        'President',
        'Runs the club and keeps everything on track',
        array[
          'manage_settings',
          'manage_membership',
          'manage_events',
          'manage_attendance',
          'manage_finances',
          'manage_forms',
          'manage_data_tables',
          'manage_leadership',
          'send_announcements',
          'moderate_chat'
        ]::public.club_permission[],
        false,
        0
      )
      returning * into president;
    end if;

    insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
    values (president.id, target_club, founder, auth.uid())
    on conflict (role_id, user_id) do nothing;
  end if;

  -- ---------------------------------------------------------------- reject --
  if not approved and previous_status = 'approved' then
    update public.memberships
    set status = 'removed',
        joined_at = null
    where club_id = target_club
      and user_id = founder;

    delete from public.role_assignments
    where club_id = target_club
      and user_id = founder;

    perform private.record_audit(
      'membership.revoked', 'club', target_club,
      jsonb_build_object('user_id', founder)
    );
  end if;

  return updated_club;
end;
$$;

comment on function public.review_club(uuid, boolean, text) is
  'Administrator club decision. SECURITY DEFINER: requires three distinct student verifications before approving, provisions the Founder membership and President assignment on approval, revokes them on rejection of an approved club, and reuses an existing President role so customised permissions survive.';

commit;
