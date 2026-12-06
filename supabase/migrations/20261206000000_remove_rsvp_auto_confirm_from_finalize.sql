-- ============================================================================
-- Clubset :: 2026-12-06 -- stop auto-confirming RSVPs in finalize_attendance()
--
-- PRD 53.10: RSVP means INTENT, not confirmed attendance. The bulk UPDATE in
-- 20261117000200:55-62 converted every unresolved rsvp_pending row (where
-- finalized_at is null) into attended, granting false attendance credit.
--
-- This removes only that conversion block. Event finalization still:
--   * sets events.attendance_finalized = true,
--   * is gated by manage_attendance / is_club_admin (SECURITY DEFINER),
--   * writes the attendance.finalized audit entry,
--   * returns the same summary shape (attended / did_not_attend /
--     not_applicable counts; rsvp_pending rows are simply not counted).
--
-- Vetoed rows (did_not_attend, finalized_at set) were already excluded by the
-- status = 'rsvp_pending' predicate and remain untouched. Manual attendance
-- rows are untouched. No table/column/policy/grant changes.
--
-- ROLLBACK
--   Recreate finalize_attendance() from 20261117000200 (the applied version
--   with the rsvp_pending -> attended bulk UPDATE).
-- ============================================================================

begin;

create or replace function public.finalize_attendance(target_event uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  target_club uuid;
  summary jsonb;
begin
  select club_id into target_club from public.events where id = target_event;

  if target_club is null then
    raise exception 'Event not found' using errcode = 'P0002';
  end if;

  if not (
    public.has_club_permission(target_club, 'manage_attendance')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to finalize attendance'
      using errcode = '42501';
  end if;

  update public.events set attendance_finalized = true where id = target_event;

  -- Intentional: no bulk conversion of rsvp_pending rows. Unresolved RSVPs
  -- stay rsvp_pending after finalization and are excluded from finalized
  -- attendance stats (PRD 34). Only explicit confirmation or independent
  -- attendance evidence grants credit.

  select jsonb_build_object(
    'attended', count(*) filter (where status = 'attended'),
    'did_not_attend', count(*) filter (where status = 'did_not_attend'),
    'not_applicable', count(*) filter (where status = 'not_applicable')
  ) into summary
  from public.attendance
  where event_id = target_event;

  perform private.record_audit(
    'attendance.finalized', 'event', target_event, summary
  );

  return summary;
end;
$$;

comment on function public.finalize_attendance(uuid) is
  'Finalizes attendance for one event. Does not auto-confirm unresolved RSVPs; pending records stay rsvp_pending. SECURITY DEFINER with an explicit manage_attendance / club-admin gate.';

revoke all on function public.finalize_attendance(uuid) from public, anon;
grant execute on function public.finalize_attendance(uuid)
  to authenticated, service_role;

commit;
