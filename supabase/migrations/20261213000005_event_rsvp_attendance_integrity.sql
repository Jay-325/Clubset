-- ============================================================================
-- Clubset :: 2026-12-13 -- event, RSVP, attendance integrity
--
-- FIND-05: Existing policies allow writes without all intended membership and
-- business-rule checks.
--
-- RSVP: rsvps_insert_via_rpc only checks user_id = auth.uid() -- no membership
--   or rsvp_enabled check. Direct INSERT bypasses set_rsvp() RPC.
-- Events: events_insert_leader lacks date/kind validation.
-- Attendance: attendance_insert_leader lacks status/source validation.
--
-- Fix: Tighten policies with business-rule validation in WITH CHECK clauses.
-- The authoritative paths remain the RPCs (set_rsvp, add_manual_attendance,
-- correct_attendance, veto_rsvp, finalize_attendance).
--
-- ROLLBACK
--   Restore policies from 20260101000003_events_attendance.sql
-- ============================================================================

begin;

-- ============================================================================
-- 1. RSVP: require active membership, rsvp_enabled, valid status
-- ============================================================================

drop policy if exists rsvps_insert_via_rpc on public.rsvps;

create policy rsvps_insert_via_rpc on public.rsvps
  for insert
  with check (
    user_id = auth.uid()
    and public.is_club_member(
      (select club_id from public.events where id = rsvps.event_id)
    )
    and (select rsvp_enabled from public.events where id = rsvps.event_id)
    and status in ('going', 'maybe', 'not_going')
  );

comment on policy rsvps_insert_via_rpc on public.rsvps is
  'Members may RSVP to events in their club where RSVP is enabled. Mirrors set_rsvp() RPC checks.';

-- ============================================================================
-- 2. Events: validate dates and kind
-- ============================================================================

drop policy if exists events_insert_leader on public.events;

create policy events_insert_leader on public.events
  for insert
  with check (
    created_by = auth.uid()
    and public.has_club_permission(club_id, 'manage_events')
    and starts_at < ends_at
    and kind in ('meeting', 'event', 'deadline', 'other')
  );

comment on policy events_insert_leader on public.events is
  'Leaders with manage_events may create events. Validates dates and kind.';

-- ============================================================================
-- 3. Attendance: validate status and source
-- ============================================================================

drop policy if exists attendance_insert_leader on public.attendance;

create policy attendance_insert_leader on public.attendance
  for insert
  with check (
    exists (
      select 1 from public.events e
      where e.id = attendance.event_id
        and (public.has_club_permission(e.club_id, 'manage_attendance')
             or public.is_club_admin(e.club_id))
    )
    and status in ('attended', 'did_not_attend', 'rsvp_pending', 'not_applicable')
    and source in ('rsvp', 'manual')
  );

comment on policy attendance_insert_leader on public.attendance is
  'Leaders with manage_attendance or club admins may record attendance. Validates status and source.';

commit;