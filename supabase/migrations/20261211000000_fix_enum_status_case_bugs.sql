-- ============================================================================
-- Clubset :: 2026-12-11 -- fix enum status CASE bugs in write-path RPCs
--
-- Fixes confirmed against the local Docker Supabase stack:
--
--  1. review_membership(): assigns a bare CASE literal 'active'/'rejected' to
--     the memberships.status column, which is of type membership_status.
--     Postgres rejects it: 42804 column "status" is of type membership_status
--     but expression is of type text. Leaders cannot accept or decline join
--     requests at all. Add an explicit ::public.membership_status cast.
--
--  2. set_rsvp(): assigns bare CASE literals 'going'/'not_going' to the
--     rsvps.status column, which is of type rsvp_status. Same 42804 error.
--     RSVPs are never recorded. Add ::public.rsvp_status casts in both the
--     INSERT and the ON CONFLICT UPDATE.
--
--  3. review_application(): assigns a bare CASE literal 'accepted'/'rejected'
--     to leadership_applications.status (type application_status) without a
--     cast, and sets `review_notes = review_notes` which is ambiguous between
--     the function parameter and the table column (42702). Applications cannot
--     be reviewed at all. Cast the CASE to ::public.application_status and
--     store the parameter through a distinctly-named local variable so the
--     reviewer's note is actually saved.
--
-- The same class was fixed once before for attendance in
-- 20261104000000_fix_write_path_bugs.sql; this migration applies the same
-- pattern to the three remaining functions.
--
-- Security: none of these functions change security properties. RLS policies
-- and EXECUTE grants are untouched. admin_allowlist is never referenced.
-- ============================================================================

begin;

-- ---------------------------------------------------------------------------
-- 1. review_membership(): cast the CASE literal to membership_status
-- ---------------------------------------------------------------------------
create or replace function public.review_membership(target_membership uuid, accept boolean)
returns public.memberships
language plpgsql
security invoker
set search_path = public
as $$
declare
  target_club uuid;
  updated_membership public.memberships;
begin
  select club_id into target_club from public.memberships where id = target_membership;

  if target_club is null then
    raise exception 'Membership request not found' using errcode = 'P0002';
  end if;

  if not (
    public.has_club_permission(target_club, 'manage_membership')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to review join requests'
      using errcode = '42501';
  end if;

  update public.memberships
  set status = case when accept then 'active' else 'rejected' end::public.membership_status,
      joined_at = case when accept then now() else null end
  where id = target_membership
  returning * into updated_membership;

  return updated_membership;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. set_rsvp(): cast the CASE literal to rsvp_status (INSERT + UPDATE)
-- ---------------------------------------------------------------------------
create or replace function public.set_rsvp(target_event uuid, going boolean)
returns public.rsvps
language plpgsql
security invoker
set search_path = public
as $$
declare
  target_club uuid;
  rsvp_enabled boolean;
  result public.rsvps;
begin
  select e.club_id, e.rsvp_enabled into target_club, rsvp_enabled
  from public.events e where e.id = target_event;

  if target_club is null then
    raise exception 'Event not found' using errcode = 'P0002';
  end if;

  -- Only members of the club the event belongs to may RSVP.
  if not public.is_club_member(target_club) then
    raise exception 'Join this club before RSVPing to its events'
      using errcode = '42501';
  end if;

  if not rsvp_enabled then
    raise exception 'RSVP is turned off for this event' using errcode = '23514';
  end if;

  insert into public.rsvps (event_id, user_id, status)
  values (
    target_event,
    auth.uid(),
    case when going then 'going' else 'not_going' end::public.rsvp_status
  )
  on conflict (event_id, user_id) do update
    set status = case when going then 'going' else 'not_going' end::public.rsvp_status,
        updated_at = now()
  returning * into result;

  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. review_application(): cast CASE to application_status; store reviewer's
--    note through a local variable so the parameter name does not collide
--    with the table column (which would raise 42702).
-- ---------------------------------------------------------------------------
create or replace function public.review_application(target_application uuid, accept boolean, review_notes text default null::text)
returns public.leadership_applications
language plpgsql
security definer
set search_path = public
as $$
declare
  app public.leadership_applications;
  result public.leadership_applications;
  p_review_notes text := review_notes;
begin
  select * into app
  from public.leadership_applications
  where id = target_application;

  if app.id is null then
    raise exception 'Application not found' using errcode = 'P0002';
  end if;

  if app.applicant_id = auth.uid() then
    raise exception 'You cannot review your own application' using errcode = '42501';
  end if;

  if not (
    exists (
      select 1 from public.role_assignments ra
      where ra.role_id = app.role_id and ra.user_id = auth.uid()
    )
    or exists (
      select 1
      from public.role_assignments ra
      join public.leadership_roles lr on lr.id = ra.role_id
      where ra.club_id = app.club_id
        and ra.user_id = auth.uid()
        and lr.is_review_supervisor
    )
    or public.has_club_permission(app.club_id, 'manage_leadership')
    or public.is_club_admin(app.club_id)
  ) then
    raise exception 'You are not the reviewer for this position' using errcode = '42501';
  end if;

  update public.leadership_applications
  set status = case when accept then 'accepted' else 'rejected' end::public.application_status,
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      review_notes = p_review_notes,
      updated_at = now()
  where id = target_application
  returning * into result;

  -- Never grant a role for an update that did not happen.
  if result.id is null then
    raise exception 'Application could not be updated' using errcode = '42501';
  end if;

  -- Accepting grants the role automatically (PRD 46: one entry, reused).
  if accept then
    insert into public.role_assignments (role_id, club_id, user_id, assigned_by)
    values (app.role_id, app.club_id, app.applicant_id, auth.uid())
    on conflict (role_id, user_id) do nothing;
  end if;

  perform private.record_audit(
    'leadership.application_reviewed', 'application', target_application,
    jsonb_build_object('accepted', accept, 'applicant_id', app.applicant_id)
  );

  return result;
end;
$$;

comment on function public.review_membership(uuid, boolean) is
  'Accepts or declines a pending join request. SECURITY INVOKER: requires manage_membership or is_club_admin. Fixed enum cast for membership_status.';

comment on function public.set_rsvp(uuid, boolean) is
  'Records or updates an RSVP for an event. SECURITY INVOKER: requires club membership and rsvp_enabled. Fixed enum cast for rsvp_status.';

comment on function public.review_application(uuid, boolean, text) is
  'Accepts or rejects a leadership application. SECURITY DEFINER: caller must be a reviewer or admin. Fixed enum cast for application_status and ambiguous review_notes reference.';

commit;
