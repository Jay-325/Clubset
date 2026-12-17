-- ============================================================================
-- Clubset :: 2026-12-15 -- fix attendance/form audit permissions
--
-- Defect A: correct_attendance() and veto_rsvp() are SECURITY INVOKER but
--           call private.record_audit() which is revoked from authenticated.
--           Fix: Make them SECURITY DEFINER like finalize_attendance().
-- Defect B: publish_form() has the same issue.
--
-- Both functions already perform explicit authorization checks using
-- has_club_permission()/is_club_admin() and auth.uid(), so SECURITY DEFINER
-- is safe and follows the established pattern.
--
-- ROLLBACK:
--   Restore functions from 20261117000200_fix_finalize_attendance_definer.sql
--   and earlier form migrations.
-- ============================================================================

begin;

-- ============================================================================
-- 1. correct_attendance: SECURITY DEFINER (was SECURITY INVOKER)
-- ============================================================================

create or replace function public.correct_attendance(target_attendance uuid, new_status attendance_status, correction_reason text DEFAULT NULL::text)
returns attendance
language plpgsql
security definer
set search_path = public
as $function$
declare
  target_event uuid;
  target_club uuid;
  record_row public.attendance;
  previous_status public.attendance_status;
begin
  select a.event_id, e.club_id into target_event, target_club
  from public.attendance a
  join public.events e on e.id = a.event_id
  where a.id = target_attendance;

  if target_event is null then
    raise exception 'Attendance record not found' using errcode = 'P0002';
  end if;

  if not (
    public.has_club_permission(target_club, 'manage_attendance')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to correct attendance'
      using errcode = '42501';
  end if;

  select status into previous_status
  from public.attendance where id = target_attendance;

  update public.attendance
  set status = new_status,
      source = 'manual',
      finalized_by = auth.uid(),
      finalized_at = now(),
      note = correction_reason
  where id = target_attendance
  returning * into record_row;

  insert into public.attendance_corrections (
    attendance_id, event_id, user_id, original_status, new_status, corrected_by, reason
  )
  values (
    target_attendance, target_event, record_row.user_id,
    previous_status, new_status, auth.uid(), correction_reason
  );

  perform private.record_audit(
    'attendance.corrected',
    'attendance',
    target_attendance,
    jsonb_build_object(
      'event_id', target_event,
      'user_id', record_row.user_id,
      'from', previous_status,
      'to', new_status,
      'reason', correction_reason
    )
  );

  return record_row;
end;
$function$;

comment on function public.correct_attendance(uuid, attendance_status, text) is
  'Corrects an attendance record. SECURITY DEFINER: requires manage_attendance or is_club_admin. Calls private.record_audit for audit trail.';

-- ============================================================================
-- 2. veto_rsvp: SECURITY DEFINER (was SECURITY INVOKER)
-- ============================================================================

create or replace function public.veto_rsvp(target_attendance uuid, correction_reason text DEFAULT NULL::text)
returns attendance
language plpgsql
security definer
set search_path = public
as $function$
begin
  return public.correct_attendance(target_attendance, 'did_not_attend', correction_reason);
end;
$function$;

comment on function public.veto_rsvp(uuid, text) is
  'Vetos an RSVP by marking attendance as did_not_attend. SECURITY DEFINER: requires manage_attendance or is_club_admin. Delegates to correct_attendance.';

-- ============================================================================
-- 3. publish_form: SECURITY DEFINER (was SECURITY INVOKER)
--     Audit now handled by forms_validate_publish trigger
-- ============================================================================

create or replace function public.publish_form(target_form uuid)
returns forms
language plpgsql
security definer
set search_path = public
as $function$
declare
  target_club uuid;
  question_count integer;
  updated_form public.forms;
begin
  select f.club_id into target_club from public.forms f where f.id = target_form;

  if target_club is null then
    raise exception 'Form not found' using errcode = 'P0002';
  end if;

  if not (
    public.has_club_permission(target_club, 'manage_forms')
    or public.is_club_admin(target_club)
  ) then
    raise exception 'You do not have permission to publish forms'
      using errcode = '42501';
  end if;

  select count(*) into question_count
  from public.form_questions where form_id = target_form;

  if question_count = 0 then
    raise exception 'Add at least one question before publishing'
      using errcode = '23514';
  end if;

  update public.forms
  set status = 'published', updated_at = now()
  where id = target_form
  returning * into updated_form;

  -- Audit is now handled by forms_validate_publish trigger
  return updated_form;
end;
$function$;

comment on function public.publish_form(uuid) is
  'Publishes a form. SECURITY DEFINER: requires manage_forms or is_club_admin. Audit handled by forms_validate_publish trigger.';

commit;