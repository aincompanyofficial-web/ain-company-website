-- Delete a donation project and its descriptive data while preserving all financial history.
-- Run this migration in the Supabase SQL editor or through the project's migration workflow.

create or replace function public.delete_donation_project_preserve_financial_records(
  p_project_id uuid
)
returns text[]
language plpgsql
security invoker
set search_path = public, storage
as $$
declare
  v_storage_paths text[] := array[]::text[];
begin
  if p_project_id is null then
    raise exception 'Project ID is required';
  end if;

  -- Lock the project row so concurrent edits/deletes cannot race this operation.
  perform 1
  from public.donation_projects
  where id = p_project_id
  for update;

  if not found then
    raise exception 'Donation project not found';
  end if;

  -- Preserve donation rows and all amounts/statuses/receipts; only detach the
  -- optional project reference so the project itself can be removed.
  update public.donations
     set project_id = null
   where project_id = p_project_id;

  -- Preserve notification history as well, while removing its project link.
  update public.donation_notifications
     set project_id = null
   where project_id = p_project_id;

  -- Keep payment-method rows that may be referenced by historical donations,
  -- but detach and deactivate them so they cannot be used for new donations.
  update public.donation_payment_methods
     set project_id = null,
         is_active = false
   where project_id = p_project_id;

  -- Collect object paths before deleting the image metadata rows.
  select coalesce(array_agg(storage_path), array[]::text[])
    into v_storage_paths
    from public.donation_project_media
   where project_id = p_project_id
     and storage_path is not null;

  delete from public.donation_project_media
   where project_id = p_project_id;

  delete from public.donation_project_goals
   where project_id = p_project_id;

  -- Any unexpected FK still blocks this statement and rolls back every change
  -- above, preventing a partial deletion or loss of financial history.
  delete from public.donation_projects
   where id = p_project_id;

  return v_storage_paths;
end;
$$;

revoke all on function public.delete_donation_project_preserve_financial_records(uuid) from public;
grant execute on function public.delete_donation_project_preserve_financial_records(uuid) to authenticated;
