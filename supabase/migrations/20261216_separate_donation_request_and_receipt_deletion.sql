-- Preserve receipt/notification items independently from donation requests.
alter table public.donation_notifications
  add column if not exists proof_storage_path text;

alter table public.donations
  alter column proof_storage_path drop not null;

update public.donation_notifications n
set proof_storage_path = d.proof_storage_path
from public.donations d
where n.donation_id = d.id
  and d.proof_storage_path is not null
  and n.proof_storage_path is null;

create or replace function public.admin_delete_donation_records(p_donation_ids uuid[] default null::uuid[])
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_count integer;
begin
  if auth.uid() is distinct from '8dd090b5-d63d-46b8-8bce-ad4aafdc42de'::uuid then
    raise exception 'غير مصرح بتنفيذ حذف طلبات التبرع';
  end if;

  -- Create a standalone notification receipt if a donation has a file but no notification row.
  insert into public.donation_notifications
    (project_id, donation_id, notification_type, title_ar, title_en, message_ar, message_en, is_read, created_at, proof_storage_path)
  select d.project_id, d.id, 'donation_receipt',
         'إيصال تحويل محفوظ', 'Saved transfer receipt',
         'إيصال تحويل محفوظ للمتبرع ' || d.donor_name,
         'Transfer receipt preserved for donor ' || d.donor_name,
         false, now(), d.proof_storage_path
  from public.donations d
  where d.proof_storage_path is not null
    and (p_donation_ids is null or d.id = any(p_donation_ids))
    and not exists (select 1 from public.donation_notifications n where n.donation_id = d.id);

  -- Detach notifications and preserve their receipt path before deleting donation rows.
  update public.donation_notifications n
  set proof_storage_path = coalesce(n.proof_storage_path, d.proof_storage_path),
      donation_id = null
  from public.donations d
  where n.donation_id = d.id
    and (p_donation_ids is null or d.id = any(p_donation_ids));

  delete from public.donation_audit_logs a
  where a.donation_id in (
    select d.id from public.donations d
    where p_donation_ids is null or d.id = any(p_donation_ids)
  );

  delete from public.donations d
  where p_donation_ids is null or d.id = any(p_donation_ids);
  get diagnostics v_count = row_count;
  return jsonb_build_object('deleted_count', v_count);
end;
$function$;

create or replace function public.admin_delete_donation_notifications(p_notification_ids uuid[] default null::uuid[])
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_count integer;
begin
  if auth.uid() is distinct from '8dd090b5-d63d-46b8-8bce-ad4aafdc42de'::uuid then
    raise exception 'غير مصرح بتنفيذ حذف الإشعارات';
  end if;

  update public.donations d
  set proof_storage_path = null
  where exists (
    select 1 from public.donation_notifications n
    where n.donation_id = d.id
      and (p_notification_ids is null or n.id = any(p_notification_ids))
  );

  delete from public.donation_notifications n
  where p_notification_ids is null or n.id = any(p_notification_ids);
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

create or replace function public.admin_clear_donation_receipts(p_donation_ids uuid[] default null::uuid[])
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_count integer;
begin
  if auth.uid() is distinct from '8dd090b5-d63d-46b8-8bce-ad4aafdc42de'::uuid then
    raise exception 'غير مصرح بتنفيذ حذف إيصالات التبرع';
  end if;

  delete from public.donation_notifications n
  where n.donation_id in (
    select d.id from public.donations d
    where p_donation_ids is null or d.id = any(p_donation_ids)
  );

  update public.donations d
  set proof_storage_path = null
  where (p_donation_ids is null or d.id = any(p_donation_ids))
    and d.proof_storage_path is not null;
  get diagnostics v_count = row_count;
  return v_count;
end;
$function$;

revoke all on function public.admin_delete_donation_records(uuid[]) from public, anon;
revoke all on function public.admin_delete_donation_notifications(uuid[]) from public, anon;
revoke all on function public.admin_clear_donation_receipts(uuid[]) from public, anon;
grant execute on function public.admin_delete_donation_records(uuid[]) to authenticated;
grant execute on function public.admin_delete_donation_notifications(uuid[]) to authenticated;
grant execute on function public.admin_clear_donation_receipts(uuid[]) to authenticated;
