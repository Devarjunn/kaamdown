-- V2 follow-up: Allow a workspace owner to permanently delete a Family or Team group.
-- Child rows (members, invitations, shared_tasks, shared_checklists, shared_checklist_items)
-- cascade via foreign keys referencing public.workspaces(id).
-- UNAPPLIED TO HOSTED — requires explicit owner approval before remote push.

create or replace function public.delete_workspace(
  p_workspace_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not public.is_workspace_owner(p_workspace_id) then
    raise exception 'Only the group owner can delete this group' using errcode = '42501';
  end if;

  delete from public.workspaces
  where id = p_workspace_id and owner_id = auth.uid();

  if not found then
    raise exception 'Group not found' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.delete_workspace(uuid) from anon, public;
grant execute on function public.delete_workspace(uuid) to authenticated;
