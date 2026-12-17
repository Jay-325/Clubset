-- ============================================================================
-- Clubset :: 2026-12-15 -- fix form publishing bypass
--
-- Priority A: The forms_write policy allows direct UPDATE forms SET status = 'published'
-- which bypasses the question-count validation and the form.published audit event.
--
-- Fix: Add a BEFORE UPDATE trigger on forms that validates status transitions to
-- 'published'. The trigger enforces the same business rules as publish_form():
--   * Form must have at least one question
--   * Caller must have manage_forms or is_club_admin on the club
--   * Creates the form.published audit record atomically
--
-- This preserves authorized draft editing while routing publishing through
-- the validated and audited path.
--
-- ROLLBACK:
--   Drop the trigger and function.
-- ============================================================================

begin;

create or replace function public.forms_validate_publish()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  target_club uuid;
  question_count integer;
begin
  -- Only validate when status is changing to 'published'
  if new.status = 'published' and old.status is distinct from 'published' then
    -- Verify the form belongs to a club
    target_club := new.club_id;

    -- Authorization: caller must have manage_forms or be club admin
    if not (
      public.has_club_permission(target_club, 'manage_forms')
      or public.is_club_admin(target_club)
    ) then
      raise exception 'You do not have permission to publish forms'
        using errcode = '42501';
    end if;

    -- Business rule: form must have at least one question
    select count(*) into question_count
    from public.form_questions
    where form_id = new.id;

    if question_count = 0 then
      raise exception 'Add at least one question before publishing'
        using errcode = '23514';
    end if;

    -- Audit the publication atomically
    perform private.record_audit(
      'form.published', 'form', new.id,
      '{}'::jsonb
    );
  end if;

  -- Allow all other status transitions (draft -> draft, published -> closed, etc.)
  -- The forms_write policy already governs who can modify forms
  return new;
end;
$$;

comment on function public.forms_validate_publish() is
  'BEFORE UPDATE guard on forms: validates transitions to published status. Enforces manage_forms/is_club_admin, question count >= 1, and writes form.published audit record.';

drop trigger if exists forms_validate_publish on public.forms;

create trigger forms_validate_publish
  before update on public.forms
  for each row execute function public.forms_validate_publish();

comment on trigger forms_validate_publish on public.forms is
  'Validates status transitions to published; enforces authorization and question count; writes audit.';

commit;