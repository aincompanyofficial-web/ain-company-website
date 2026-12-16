-- Delete a donation project and its descriptive data while preserving all financial history.
-- Applied to production Supabase on 2026-12-16.
-- Historical donation amounts, currencies, statuses, receipt paths and timestamps are retained.
-- Project/goal links are detached and descriptive project media is removed.

alter table public.donations
  add column if not exists project_title_snapshot text,
  add column if not exists goal_amount_snapshot numeric,
  add column if not exists goal_currency_snapshot text;

alter table public.donation_audit_logs
  add column if not exists project_title_snapshot text;

alter table public.donations
  drop constraint if exists donation_project_goal_fk,
  drop constraint if exists donation_payment_method_fk,
  alter column project_id drop not null,
  alter column goal_id drop not null;

alter table public.donation_payment_methods
  alter column project_id drop not null;

create or replace function public.delete_donation_project_preserve_financial_records(
  p_project_id uuid
)
returns text[]
language plpgsql
security definer
set search_path = public, storage
as $$
declare
  v_storage_paths text[] := array[]::text[];
  v_project_title text;
begin
  -- Restrict this privileged operation to the existing project manager.
  if auth.uid() is distinct from '8dd090b5-d63d-46b8-8bce-ad4aafdc42de'::uuid then
    raise exception 'Not authorized to delete donation projects';
  end if;

  if p_project_id is null then
    raise exception 'Project ID is required';
  end if;

  select title_ar
    into v_project_title
    from public.donation_projects
   where id = p_project_id
   for update;

  if not found then
    raise exception 'Donation project not found';
  end if;

  -- Preserve each donation's financial fields and receipt path.
  update public.donations d
     set project_title_snapshot = coalesce(d.project_title_snapshot, v_project_title),
         goal_amount_snapshot = coalesce(d.goal_amount_snapshot, g.goal_amount),
         goal_currency_snapshot = coalesce(d.goal_currency_snapshot, g.currency_code),
         project_id = null,
         goal_id = null
    from public.donation_project_goals g
   where d.project_id = p_project_id
     and g.project_id = p_project_id
     and d.goal_id = g.id;

  update public.donations
     set project_title_snapshot = coalesce(project_title_snapshot, v_project_title),
         project_id = null,
         goal_id = null
   where project_id = p_project_id;

  update public.donation_audit_logs
     set project_title_snapshot = coalesce(project_title_snapshot, v_project_title),
         project_id = null
   where project_id = p_project_id;

  update public.donation_notifications
     set project_id = null
   where project_id = p_project_id;

  -- Retain payment methods for historical references, but deactivate them.
  update public.donation_payment_methods
     set project_id = null,
         is_active = false
   where project_id = p_project_id;

  select coalesce(array_agg(storage_path), array[]::text[])
    into v_storage_paths
    from public.donation_project_media
   where project_id = p_project_id
     and storage_path is not null;

  delete from public.donation_project_media
   where project_id = p_project_id;

  delete from public.donation_project_goals
   where project_id = p_project_id;

  delete from public.donation_projects
   where id = p_project_id;

  return v_storage_paths;
end;
$$;

revoke all on function public.delete_donation_project_preserve_financial_records(uuid) from public, anon;
grant execute on function public.delete_donation_project_preserve_financial_records(uuid) to authenticated;

notify pgrst, 'reload schema';
