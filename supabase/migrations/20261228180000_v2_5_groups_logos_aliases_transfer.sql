-- V2.5-03 through V2.5-05: Group logos (private bucket workspace-logos),
-- up to 5 private member aliases per viewer per target per group,
-- nullable shared_tasks.assignee_id for unassigned returned work,
-- transactional departure / member removal with consequence previews,
-- and 7-day consensual ownership transfers.
-- UNAPPLIED TO HOSTED — requires explicit owner review and approval before remote push.

-- 1. Workspace logo metadata + private storage bucket
alter table public.workspaces
  add column if not exists logo_path text,
  add column if not exists logo_mime_type text,
  add column if not exists logo_updated_at timestamptz;

alter table public.workspaces
  drop constraint if exists workspaces_logo_path_check;
alter table public.workspaces
  add constraint workspaces_logo_path_check check (
    logo_path is null
    or logo_path ~ ('^' || id::text || '/[A-Za-z0-9_-]{8,80}\.(jpg|png|webp)$')
  );

alter table public.workspaces
  drop constraint if exists workspaces_logo_mime_type_check;
alter table public.workspaces
  add constraint workspaces_logo_mime_type_check check (
    logo_mime_type is null
    or logo_mime_type in ('image/jpeg', 'image/png', 'image/webp')
  );

alter table public.workspaces
  drop constraint if exists workspaces_logo_pair_check;
alter table public.workspaces
  add constraint workspaces_logo_pair_check check (
    (logo_path is null and logo_mime_type is null)
    or (logo_path is not null and logo_mime_type is not null)
  );

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'workspace-logos',
  'workspace-logos',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set
  public = false,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

-- Only current members may read the currently attached group logo (orphans stay hidden);
-- only the current group owner may upload, replace or delete logo objects under <workspace-id>/.
drop policy if exists workspace_logos_member_select on storage.objects;
create policy workspace_logos_member_select on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'workspace-logos'
    and public.is_non_anon_auth()
    and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
    and (
      public.is_workspace_owner(((storage.foldername(name))[1])::uuid)
      or (
        public.is_workspace_member(((storage.foldername(name))[1])::uuid)
        and exists (
          select 1
          from public.workspaces w
          where w.id = ((storage.foldername(name))[1])::uuid
            and w.logo_path = name
        )
      )
    )
  );

drop policy if exists workspace_logos_owner_insert on storage.objects;
create policy workspace_logos_owner_insert on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'workspace-logos'
    and public.is_non_anon_auth()
    and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
    and public.is_workspace_owner(((storage.foldername(name))[1])::uuid)
  );

drop policy if exists workspace_logos_owner_update on storage.objects;
create policy workspace_logos_owner_update on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'workspace-logos'
    and public.is_non_anon_auth()
    and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
    and public.is_workspace_owner(((storage.foldername(name))[1])::uuid)
  )
  with check (
    bucket_id = 'workspace-logos'
    and public.is_non_anon_auth()
    and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
    and public.is_workspace_owner(((storage.foldername(name))[1])::uuid)
  );

drop policy if exists workspace_logos_owner_delete on storage.objects;
create policy workspace_logos_owner_delete on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'workspace-logos'
    and public.is_non_anon_auth()
    and (storage.foldername(name))[1] ~ '^[0-9a-fA-F-]{36}$'
    and public.is_workspace_owner(((storage.foldername(name))[1])::uuid)
  );

create or replace function public.set_workspace_logo(
  p_workspace_id uuid,
  p_logo_path text,
  p_mime_type text
)
returns public.workspaces
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws public.workspaces;
begin
  if not public.is_non_anon_auth() or not public.is_workspace_owner(p_workspace_id) then
    raise exception 'Only the group owner can update the logo' using errcode = '42501';
  end if;

  update public.workspaces
  set logo_path = p_logo_path,
      logo_mime_type = p_mime_type,
      logo_updated_at = statement_timestamp()
  where id = p_workspace_id
  returning * into v_ws;

  if not found then
    raise exception 'Group not found' using errcode = 'P0002';
  end if;
  return v_ws;
end;
$$;

create or replace function public.clear_workspace_logo(
  p_workspace_id uuid
)
returns public.workspaces
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws public.workspaces;
begin
  if not public.is_non_anon_auth() or not public.is_workspace_owner(p_workspace_id) then
    raise exception 'Only the group owner can remove the logo' using errcode = '42501';
  end if;

  update public.workspaces
  set logo_path = null,
      logo_mime_type = null,
      logo_updated_at = statement_timestamp()
  where id = p_workspace_id
  returning * into v_ws;

  if not found then
    raise exception 'Group not found' using errcode = 'P0002';
  end if;
  return v_ws;
end;
$$;

-- 2. Private viewer-scoped aliases (up to 5 per viewer per member per workspace)
create table if not exists public.workspace_member_aliases (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  viewer_id uuid not null references auth.users (id) on delete cascade,
  target_user_id uuid not null,
  alias text not null check (char_length(btrim(alias)) between 1 and 40),
  normalized_alias text not null check (char_length(normalized_alias) between 1 and 40),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  foreign key (workspace_id, viewer_id)
    references public.workspace_members (workspace_id, user_id) on delete cascade,
  foreign key (workspace_id, target_user_id)
    references public.workspace_members (workspace_id, user_id) on delete cascade,
  unique (workspace_id, viewer_id, target_user_id, normalized_alias)
);

create index if not exists idx_member_aliases_viewer_ws
  on public.workspace_member_aliases (workspace_id, viewer_id, target_user_id);

alter table public.workspace_member_aliases enable row level security;
alter table public.workspace_member_aliases force row level security;

revoke all on table public.workspace_member_aliases from anon, public;
grant select, insert, update, delete on table public.workspace_member_aliases to authenticated;
revoke update (id, workspace_id, viewer_id, target_user_id, created_at)
  on table public.workspace_member_aliases from authenticated;

drop policy if exists workspace_member_aliases_viewer_all on public.workspace_member_aliases;
create policy workspace_member_aliases_viewer_all on public.workspace_member_aliases
  for all
  to authenticated
  using (
    public.is_non_anon_auth()
    and viewer_id = (select auth.uid())
    and public.is_workspace_member(workspace_id)
  )
  with check (
    public.is_non_anon_auth()
    and viewer_id = (select auth.uid())
    and public.is_workspace_member(workspace_id)
    and exists (
      select 1
      from public.workspace_members target
      where target.workspace_id = workspace_member_aliases.workspace_id
        and target.user_id = workspace_member_aliases.target_user_id
    )
  );

create or replace function public.maintain_member_alias_fields()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  new.alias := btrim(new.alias);
  new.normalized_alias := lower(regexp_replace(new.alias, '\s+', ' ', 'g'));
  new.updated_at := statement_timestamp();

  if tg_op = 'INSERT' then
    -- Serialize concurrent alias inserts for the same viewer+target pair.
    perform 1
    from public.workspace_members m
    where m.workspace_id = new.workspace_id
      and m.user_id = new.target_user_id
    for update;

    select count(*)
    into v_count
    from public.workspace_member_aliases a
    where a.workspace_id = new.workspace_id
      and a.viewer_id = new.viewer_id
      and a.target_user_id = new.target_user_id;

    if v_count >= 5 then
      raise exception 'Up to 5 private aliases allowed per member in each group'
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists workspace_member_aliases_maintain on public.workspace_member_aliases;
create trigger workspace_member_aliases_maintain
  before insert or update on public.workspace_member_aliases
  for each row execute function public.maintain_member_alias_fields();

-- 3. Nullable assignee_id & unassigned shared task lifecycle
alter table public.shared_tasks
  alter column assignee_id drop not null;

alter table public.shared_tasks
  drop constraint if exists shared_tasks_state_check;
alter table public.shared_tasks
  add constraint shared_tasks_state_check check (
    state in ('pending', 'negotiating', 'accepted', 'declined', 'withdrawn', 'unassigned')
  );

alter table public.shared_tasks
  drop constraint if exists shared_tasks_unassigned_assignee_check;
alter table public.shared_tasks
  add constraint shared_tasks_unassigned_assignee_check check (
    (state = 'unassigned' and assignee_id is null and is_done = false and done_at is null)
    or (state <> 'unassigned' and assignee_id is not null)
  );

drop policy if exists shared_tasks_select on public.shared_tasks;
create policy shared_tasks_select on public.shared_tasks
  for select to authenticated
  using (
    public.is_workspace_member(workspace_id)
    and (
      state in ('accepted', 'unassigned')
      or sender_id = (select auth.uid())
      or assignee_id = (select auth.uid())
    )
  );

create or replace function public.claim_unassigned_task(
  p_task_id uuid,
  p_expected_revision integer
)
returns public.shared_tasks
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.shared_tasks;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into v_task
  from public.shared_tasks
  where id = p_task_id
  for update;

  if not found or not public.is_workspace_member(v_task.workspace_id) then
    raise exception 'Task not found' using errcode = '42501';
  end if;

  if v_task.revision <> p_expected_revision or v_task.state <> 'unassigned' or v_task.assignee_id is not null then
    raise exception 'Task already claimed or updated; refresh first' using errcode = '40001';
  end if;

  update public.shared_tasks
  set assignee_id = auth.uid(),
      state = 'accepted',
      revision = revision + 1,
      updated_at = statement_timestamp()
  where id = v_task.id
  returning * into v_task;

  return v_task;
end;
$$;

create or replace function public.reassign_unassigned_task(
  p_task_id uuid,
  p_expected_revision integer,
  p_assignee_id uuid
)
returns public.shared_tasks
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.shared_tasks;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into v_task
  from public.shared_tasks
  where id = p_task_id
  for update;

  if not found or not public.is_workspace_owner(v_task.workspace_id) then
    raise exception 'Only the group owner can reassign unassigned work' using errcode = '42501';
  end if;

  if v_task.revision <> p_expected_revision or v_task.state <> 'unassigned' then
    raise exception 'Task changed; refresh first' using errcode = '40001';
  end if;

  if not exists (
    select 1
    from public.workspace_members m
    where m.workspace_id = v_task.workspace_id
      and m.user_id = p_assignee_id
  ) then
    raise exception 'Selected member is no longer in this group' using errcode = '22023';
  end if;

  update public.shared_tasks
  set sender_id = auth.uid(),
      assignee_id = p_assignee_id,
      state = 'pending',
      proposed_due_date = null,
      proposed_due_at = null,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where id = v_task.id
  returning * into v_task;

  return v_task;
end;
$$;

-- Make existing shared task RPCs NULL-safe for unassigned tasks.
create or replace function public.set_shared_task_done(
  p_task_id uuid,
  p_expected_revision integer,
  p_done boolean
)
returns public.shared_tasks
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_task public.shared_tasks;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_task from public.shared_tasks where id = p_task_id for update;
  if not found or not public.is_workspace_member(v_task.workspace_id) then
    raise exception 'Task not found' using errcode = '42501';
  end if;
  if v_task.state <> 'accepted' or v_task.assignee_id is distinct from auth.uid() then
    raise exception 'Only the assignee can complete accepted work' using errcode = '42501';
  end if;
  if v_task.revision <> p_expected_revision then
    raise exception 'Task changed; refresh first' using errcode = '40001';
  end if;

  update public.shared_tasks
  set is_done = p_done,
      done_at = case when p_done then statement_timestamp() else null end,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where id = v_task.id returning * into v_task;

  return v_task;
end;
$$;

-- 4. Ownership transfers (1 active per group, 7-day expiry, consensual acceptance)
create table if not exists public.workspace_ownership_transfers (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  from_owner_id uuid not null references auth.users (id) on delete cascade,
  to_user_id uuid not null references auth.users (id) on delete cascade,
  status text not null default 'pending' check (
    status in ('pending', 'accepted', 'declined', 'cancelled', 'expired')
  ),
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null default (statement_timestamp() + interval '7 days'),
  resolved_at timestamptz,
  check (from_owner_id <> to_user_id)
);

create unique index if not exists idx_one_pending_transfer_per_ws
  on public.workspace_ownership_transfers (workspace_id)
  where status = 'pending';

create index if not exists idx_ownership_transfers_recipient
  on public.workspace_ownership_transfers (to_user_id, status);

alter table public.workspace_ownership_transfers enable row level security;
alter table public.workspace_ownership_transfers force row level security;

revoke all on table public.workspace_ownership_transfers from anon, public;
grant select on table public.workspace_ownership_transfers to authenticated;

drop policy if exists workspace_transfers_participants_select on public.workspace_ownership_transfers;
create policy workspace_transfers_participants_select on public.workspace_ownership_transfers
  for select
  to authenticated
  using (
    public.is_workspace_member(workspace_id)
    and (
      from_owner_id = (select auth.uid())
      or to_user_id = (select auth.uid())
    )
  );

create or replace function public.request_ownership_transfer(
  p_workspace_id uuid,
  p_to_user_id uuid
)
returns public.workspace_ownership_transfers
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transfer public.workspace_ownership_transfers;
begin
  if not public.is_non_anon_auth() or not public.is_workspace_owner(p_workspace_id) then
    raise exception 'Only the current owner can initiate ownership transfer' using errcode = '42501';
  end if;

  perform 1 from public.workspaces where id = p_workspace_id for update;

  if p_to_user_id = auth.uid() then
    raise exception 'Choose another group member' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.workspace_members m
    where m.workspace_id = p_workspace_id and m.user_id = p_to_user_id
  ) then
    raise exception 'Successor must be a current member' using errcode = '22023';
  end if;

  -- Expire any timed-out pending transfer before enforcing single active transfer.
  update public.workspace_ownership_transfers
  set status = 'expired',
      resolved_at = statement_timestamp()
  where workspace_id = p_workspace_id
    and status = 'pending'
    and expires_at <= statement_timestamp();

  if exists (
    select 1 from public.workspace_ownership_transfers
    where workspace_id = p_workspace_id and status = 'pending'
  ) then
    raise exception 'An ownership transfer is already pending' using errcode = '23505';
  end if;

  insert into public.workspace_ownership_transfers (
    workspace_id,
    from_owner_id,
    to_user_id,
    expires_at
  )
  values (
    p_workspace_id,
    auth.uid(),
    p_to_user_id,
    statement_timestamp() + interval '7 days'
  )
  returning * into v_transfer;

  return v_transfer;
end;
$$;

create or replace function public.cancel_ownership_transfer(
  p_transfer_id uuid
)
returns public.workspace_ownership_transfers
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transfer public.workspace_ownership_transfers;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into v_transfer
  from public.workspace_ownership_transfers
  where id = p_transfer_id
  for update;

  if not found or not public.is_workspace_owner(v_transfer.workspace_id)
      or v_transfer.from_owner_id <> auth.uid() then
    raise exception 'Transfer not found or not authorised' using errcode = '42501';
  end if;

  if v_transfer.status <> 'pending' then
    raise exception 'Transfer is no longer pending' using errcode = '40001';
  end if;

  update public.workspace_ownership_transfers
  set status = 'cancelled',
      resolved_at = statement_timestamp()
  where id = v_transfer.id
  returning * into v_transfer;

  return v_transfer;
end;
$$;

create or replace function public.respond_ownership_transfer(
  p_transfer_id uuid,
  p_accept boolean
)
returns public.workspace_ownership_transfers
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_transfer public.workspace_ownership_transfers;
  v_ws public.workspaces;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into v_transfer
  from public.workspace_ownership_transfers
  where id = p_transfer_id
  for update;

  if not found or v_transfer.to_user_id <> auth.uid() then
    raise exception 'Transfer invitation not found' using errcode = '42501';
  end if;

  select * into v_ws
  from public.workspaces
  where id = v_transfer.workspace_id
  for update;

  if v_transfer.status <> 'pending' then
    raise exception 'Transfer is no longer pending' using errcode = '40001';
  end if;

  if v_transfer.expires_at <= statement_timestamp() then
    update public.workspace_ownership_transfers
    set status = 'expired',
        resolved_at = statement_timestamp()
    where id = v_transfer.id;
    raise exception 'Transfer invitation expired' using errcode = '40001';
  end if;

  if v_ws.id is null or v_ws.owner_id <> v_transfer.from_owner_id
      or not public.is_workspace_member(v_transfer.workspace_id) then
    update public.workspace_ownership_transfers
    set status = 'cancelled',
        resolved_at = statement_timestamp()
    where id = v_transfer.id;
    raise exception 'Transfer participants changed' using errcode = '40001';
  end if;

  if not p_accept then
    update public.workspace_ownership_transfers
    set status = 'declined',
        resolved_at = statement_timestamp()
    where id = v_transfer.id
    returning * into v_transfer;
    return v_transfer;
  end if;

  -- Revoke invitations created under the previous ownership.
  update public.workspace_invitations
  set status = 'revoked'
  where workspace_id = v_transfer.workspace_id
    and status = 'active';

  update public.workspace_members
  set role = 'member'
  where workspace_id = v_transfer.workspace_id
    and user_id = v_transfer.from_owner_id;

  update public.workspace_members
  set role = 'owner'
  where workspace_id = v_transfer.workspace_id
    and user_id = v_transfer.to_user_id;

  update public.workspaces
  set owner_id = v_transfer.to_user_id
  where id = v_transfer.workspace_id;

  update public.workspace_ownership_transfers
  set status = 'accepted',
      resolved_at = statement_timestamp()
  where id = v_transfer.id
  returning * into v_transfer;

  return v_transfer;
end;
$$;

-- 5. Transactional departure / removal consequence preview and execution
create or replace function public.preview_workspace_departure(
  p_workspace_id uuid,
  p_target_user_id uuid default auth.uid()
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws public.workspaces;
  v_unassigned_count integer;
  v_claims_count integer;
  v_requests_count integer;
  v_aliases_count integer;
  v_digest text;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not (public.is_workspace_owner(p_workspace_id) or p_target_user_id = auth.uid()) then
    raise exception 'Permission denied' using errcode = '42501';
  end if;

  select * into v_ws from public.workspaces where id = p_workspace_id;
  if not found or not exists (
    select 1 from public.workspace_members m
    where m.workspace_id = p_workspace_id and m.user_id = p_target_user_id
  ) then
    raise exception 'Member not found' using errcode = 'P0002';
  end if;

  select count(*) into v_unassigned_count
  from public.shared_tasks t
  where t.workspace_id = p_workspace_id
    and t.state = 'accepted'
    and t.assignee_id = p_target_user_id
    and t.is_done = false;

  select count(*) into v_claims_count
  from public.shared_checklist_items i
  where i.workspace_id = p_workspace_id
    and i.claimed_by = p_target_user_id
    and i.is_done = false;

  -- Aggregate count only so private request details with third parties remain confidential.
  select count(*) into v_requests_count
  from public.shared_tasks t
  where t.workspace_id = p_workspace_id
    and t.state in ('pending', 'negotiating')
    and (t.assignee_id = p_target_user_id or t.sender_id = p_target_user_id);

  select count(*) into v_aliases_count
  from public.workspace_member_aliases a
  where a.workspace_id = p_workspace_id
    and (a.viewer_id = p_target_user_id or a.target_user_id = p_target_user_id);

  v_digest := md5(
    concat_ws(
      '|',
      v_ws.owner_id::text,
      v_unassigned_count::text,
      v_claims_count::text,
      v_requests_count::text,
      coalesce((
        select max(t.updated_at)::text from public.shared_tasks t
        where t.workspace_id = p_workspace_id
          and (t.assignee_id = p_target_user_id or t.sender_id = p_target_user_id)
      ), '0'),
      coalesce((
        select max(i.updated_at)::text from public.shared_checklist_items i
        where i.workspace_id = p_workspace_id and i.claimed_by = p_target_user_id
      ), '0')
    )
  );

  return jsonb_build_object(
    'workspace_id', p_workspace_id,
    'target_user_id', p_target_user_id,
    'is_owner', (v_ws.owner_id = p_target_user_id),
    'unassigned_tasks_count', v_unassigned_count,
    'released_claims_count', v_claims_count,
    'closed_requests_count', v_requests_count,
    'removed_aliases_count', v_aliases_count,
    'digest', v_digest
  );
end;
$$;

create or replace function public.leave_or_remove_workspace_member(
  p_workspace_id uuid,
  p_user_id uuid default auth.uid(),
  p_expected_digest text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws public.workspaces;
  v_preview jsonb;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not (public.is_workspace_owner(p_workspace_id) or p_user_id = auth.uid()) then
    raise exception 'Permission denied' using errcode = '42501';
  end if;

  select * into v_ws from public.workspaces where id = p_workspace_id for update;
  if not found then
    raise exception 'Group not found' using errcode = 'P0002';
  end if;
  if v_ws.owner_id = p_user_id then
    raise exception 'Transfer ownership before leaving or delete the group' using errcode = '42501';
  end if;

  v_preview := public.preview_workspace_departure(p_workspace_id, p_user_id);
  if p_expected_digest is not null and (v_preview ->> 'digest') <> p_expected_digest then
    raise exception 'Group activity changed; review the updated summary before confirming'
      using errcode = '40001';
  end if;

  -- Close pending incoming requests as declined.
  update public.shared_tasks
  set state = 'declined',
      proposed_due_date = null,
      proposed_due_at = null,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where workspace_id = p_workspace_id
    and state in ('pending', 'negotiating')
    and assignee_id = p_user_id;

  -- Withdraw pending/negotiating outgoing requests.
  update public.shared_tasks
  set state = 'withdrawn',
      proposed_due_date = null,
      proposed_due_at = null,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where workspace_id = p_workspace_id
    and state in ('pending', 'negotiating')
    and sender_id = p_user_id;

  -- Return unfinished accepted work to unassigned group work.
  update public.shared_tasks
  set state = 'unassigned',
      assignee_id = null,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where workspace_id = p_workspace_id
    and state = 'accepted'
    and assignee_id = p_user_id
    and is_done = false;

  -- Release unfinished checklist claims; keep completed items intact.
  update public.shared_checklist_items
  set claimed_by = null,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where workspace_id = p_workspace_id
    and claimed_by = p_user_id
    and is_done = false;

  -- Cancel any pending ownership transfer involving this member.
  update public.workspace_ownership_transfers
  set status = 'cancelled',
      resolved_at = statement_timestamp()
  where workspace_id = p_workspace_id
    and status = 'pending'
    and (to_user_id = p_user_id or from_owner_id = p_user_id);

  -- Revoke any active invites issued by departing user.
  update public.workspace_invitations
  set status = 'revoked'
  where workspace_id = p_workspace_id
    and status = 'active'
    and created_by = p_user_id;

  delete from public.workspace_member_aliases
  where workspace_id = p_workspace_id
    and (viewer_id = p_user_id or target_user_id = p_user_id);

  delete from public.workspace_members
  where workspace_id = p_workspace_id
    and user_id = p_user_id;

  return v_preview;
end;
$$;

-- Preserve backwards compatibility of remove_workspace_member(uuid, uuid)
create or replace function public.remove_workspace_member(
  p_workspace_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.leave_or_remove_workspace_member(p_workspace_id, p_user_id, null);
end;
$$;

create or replace function public.preview_workspace_deletion(
  p_workspace_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws public.workspaces;
begin
  if not public.is_non_anon_auth() or not public.is_workspace_owner(p_workspace_id) then
    raise exception 'Only the group owner can inspect deletion impact' using errcode = '42501';
  end if;

  select * into v_ws from public.workspaces where id = p_workspace_id;
  if not found then
    raise exception 'Group not found' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'workspace_id', p_workspace_id,
    'member_count', (select count(*) from public.workspace_members m where m.workspace_id = p_workspace_id),
    'shared_tasks_count', (select count(*) from public.shared_tasks t where t.workspace_id = p_workspace_id),
    'checklists_count', (select count(*) from public.shared_checklists c where c.workspace_id = p_workspace_id),
    'active_invites_count', (
      select count(*) from public.workspace_invitations i
      where i.workspace_id = p_workspace_id and i.status = 'active' and i.expires_at > statement_timestamp()
    ),
    'has_logo', (v_ws.logo_path is not null),
    'logo_path', v_ws.logo_path
  );
end;
$$;

revoke all on function public.set_workspace_logo(uuid, text, text),
  public.clear_workspace_logo(uuid),
  public.maintain_member_alias_fields(),
  public.claim_unassigned_task(uuid, integer),
  public.reassign_unassigned_task(uuid, integer, uuid),
  public.request_ownership_transfer(uuid, uuid),
  public.cancel_ownership_transfer(uuid),
  public.respond_ownership_transfer(uuid, boolean),
  public.preview_workspace_departure(uuid, uuid),
  public.leave_or_remove_workspace_member(uuid, uuid, text),
  public.preview_workspace_deletion(uuid)
  from anon, public;

grant execute on function public.set_workspace_logo(uuid, text, text),
  public.clear_workspace_logo(uuid),
  public.claim_unassigned_task(uuid, integer),
  public.reassign_unassigned_task(uuid, integer, uuid),
  public.request_ownership_transfer(uuid, uuid),
  public.cancel_ownership_transfer(uuid),
  public.respond_ownership_transfer(uuid, boolean),
  public.preview_workspace_departure(uuid, uuid),
  public.leave_or_remove_workspace_member(uuid, uuid, text),
  public.preview_workspace_deletion(uuid)
  to authenticated;
