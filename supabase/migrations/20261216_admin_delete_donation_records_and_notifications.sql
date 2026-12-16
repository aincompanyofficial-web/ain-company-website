create or replace function public.admin_delete_donation_records(p_donation_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_paths text[];
  v_count integer;
begin
  if auth.uid() is distinct from '8dd090b5-d63d-46b8-8bce-ad4aafdc42de'::uuid then
    raise exception 'غير مصرح بتنفيذ حذف طلبات التبرع';
  end if;

  select coalesce(array_agg(d.proof_storage_path) filter (where d.proof_storage_path is not null), array[]::text[])
    into v_paths
  from public.donations d
  where p_donation_ids is null or d.id = any(p_donation_ids);

  delete from public.donation_notifications n
  where n.donation_id in (
    select d.id from public.donations d
    where p_donation_ids is null or d.id = any(p_donation_ids)
  );

  delete from public.donation_audit_logs a
  where a.donation_id in (
    select d.id from public.donations d
    where p_donation_ids is null or d.id = any(p_donation_ids)
  );

  delete from public.donations d
  where p_donation_ids is null or d.id = any(p_donation_ids);
  get diagnostics v_count = row_count;

  return jsonb_build_object('deleted_count', v_count, 'proof_storage_paths', to_jsonb(v_paths));
end;
$$;

create or replace function public.admin_delete_donation_notifications(p_notification_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if auth.uid() is distinct from '8dd090b5-d63d-46b8-8bce-ad4aafdc42de'::uuid then
    raise exception 'غير مصرح بتنفيذ حذف الإشعارات';
  end if;

  delete from public.donation_notifications n
  where p_notification_ids is null or n.id = any(p_notification_ids);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke all on function public.admin_delete_donation_records(uuid[]) from public, anon;
revoke all on function public.admin_delete_donation_notifications(uuid[]) from public, anon;
grant execute on function public.admin_delete_donation_records(uuid[]) to authenticated;
grant execute on function public.admin_delete_donation_notifications(uuid[]) to authenticated;
notify pgrst, 'reload schema';
