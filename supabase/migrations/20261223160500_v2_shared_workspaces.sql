-- V2-08 through V2-15: Shared workspaces, revocable invite codes, task requests,
-- negotiation state machine, accepted work boards and atomic shared checklists.
-- UNAPPLIED TO HOSTED — requires owner review and approval before remote push.

create extension if not exists pgcrypto with schema extensions;

create or replace function public.is_non_anon_auth()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select auth.uid() is not null
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false;
$$;

-- Core tables
create table if not exists public.workspaces (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  kind text not null check (kind in ('family', 'team')),
  owner_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default statement_timestamp()
);

create table if not exists public.workspace_members (
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('owner', 'member')),
  display_name text not null check (char_length(btrim(display_name)) between 1 and 80),
  handle text not null check (handle ~ '^[a-z0-9_]{2,32}$'),
  joined_at timestamptz not null default statement_timestamp(),
  primary key (workspace_id, user_id),
  unique (workspace_id, handle)
);

create table if not exists public.workspace_invitations (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  code_hash text not null unique,
  created_by uuid not null references auth.users (id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'accepted', 'declined', 'revoked')),
  accepted_by uuid references auth.users (id) on delete set null,
  expires_at timestamptz not null,
  created_at timestamptz not null default statement_timestamp()
);

create table if not exists public.shared_tasks (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  sender_id uuid not null references auth.users (id) on delete cascade,
  assignee_id uuid not null references auth.users (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  notes text check (notes is null or char_length(notes) <= 2000),
  due_date date,
  due_at timestamptz,
  proposed_due_date date,
  proposed_due_at timestamptz,
  state text not null default 'pending' check (state in ('pending', 'negotiating', 'accepted', 'declined', 'withdrawn')),
  is_done boolean not null default false,
  done_at timestamptz,
  revision integer not null default 1 check (revision >= 1),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  check (due_date is null or due_at is null),
  check (proposed_due_date is null or proposed_due_at is null)
);

create table if not exists public.shared_checklists (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 80),
  created_by uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default statement_timestamp()
);

create table if not exists public.shared_checklist_items (
  id uuid primary key default gen_random_uuid(),
  checklist_id uuid not null references public.shared_checklists (id) on delete cascade,
  workspace_id uuid not null references public.workspaces (id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  claimed_by uuid references auth.users (id) on delete set null,
  is_done boolean not null default false,
  done_at timestamptz,
  revision integer not null default 1 check (revision >= 1),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp()
);

-- Indexes
create index if not exists idx_workspace_members_user on public.workspace_members (user_id);
create index if not exists idx_workspace_invitations_ws on public.workspace_invitations (workspace_id);
create index if not exists idx_shared_tasks_ws_state on public.shared_tasks (workspace_id, state);
create index if not exists idx_shared_tasks_assignee on public.shared_tasks (assignee_id, state);
create index if not exists idx_shared_tasks_sender on public.shared_tasks (sender_id, state);
create index if not exists idx_shared_checklists_ws on public.shared_checklists (workspace_id);
create index if not exists idx_shared_checklist_items_list on public.shared_checklist_items (checklist_id);

-- Security-definer membership helpers (prevents RLS recursion on workspace_members).
create or replace function public.is_workspace_member(p_workspace_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_non_anon_auth()
    and exists (
      select 1
      from public.workspace_members m
      where m.workspace_id = p_workspace_id
        and m.user_id = auth.uid()
    );
$$;

create or replace function public.is_workspace_owner(p_workspace_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_non_anon_auth()
    and exists (
      select 1
      from public.workspace_members m
      where m.workspace_id = p_workspace_id
        and m.user_id = auth.uid()
        and m.role = 'owner'
    );
$$;

-- Enable and force RLS on every shared table.
alter table public.workspaces enable row level security;
alter table public.workspaces force row level security;
alter table public.workspace_members enable row level security;
alter table public.workspace_members force row level security;
alter table public.workspace_invitations enable row level security;
alter table public.workspace_invitations force row level security;
alter table public.shared_tasks enable row level security;
alter table public.shared_tasks force row level security;
alter table public.shared_checklists enable row level security;
alter table public.shared_checklists force row level security;
alter table public.shared_checklist_items enable row level security;
alter table public.shared_checklist_items force row level security;

-- Lock down direct privileges; mutations requiring multi-row/state guarantees use RPCs.
revoke all on public.workspaces, public.workspace_members, public.workspace_invitations,
  public.shared_tasks, public.shared_checklists, public.shared_checklist_items
  from anon, public;

grant select on public.workspaces to authenticated;
grant select on public.workspace_members to authenticated;
grant select on public.workspace_invitations to authenticated;
grant select, insert on public.shared_tasks to authenticated;
grant select, insert, delete on public.shared_checklists to authenticated;
grant select, insert, delete on public.shared_checklist_items to authenticated;

-- RLS policies
drop policy if exists workspaces_member_select on public.workspaces;
create policy workspaces_member_select on public.workspaces
  for select to authenticated
  using (public.is_workspace_member(id));

drop policy if exists workspace_members_select on public.workspace_members;
create policy workspace_members_select on public.workspace_members
  for select to authenticated
  using (public.is_workspace_member(workspace_id));

drop policy if exists workspace_invitations_owner_select on public.workspace_invitations;
create policy workspace_invitations_owner_select on public.workspace_invitations
  for select to authenticated
  using (public.is_workspace_owner(workspace_id));

-- Pending/negotiating/declined/withdrawn visible ONLY to sender & assignee.
-- Accepted tasks visible to all current members of that workspace.
drop policy if exists shared_tasks_select on public.shared_tasks;
create policy shared_tasks_select on public.shared_tasks
  for select to authenticated
  using (
    public.is_workspace_member(workspace_id)
    and (
      state = 'accepted'
      or sender_id = auth.uid()
      or assignee_id = auth.uid()
    )
  );

drop policy if exists shared_tasks_insert on public.shared_tasks;
create policy shared_tasks_insert on public.shared_tasks
  for insert to authenticated
  with check (
    public.is_workspace_member(workspace_id)
    and sender_id = auth.uid()
    and state = 'pending'
    and is_done = false
    and done_at is null
    and proposed_due_date is null
    and proposed_due_at is null
    and revision = 1
    and exists (
      select 1
      from public.workspace_members target
      where target.workspace_id = shared_tasks.workspace_id
        and target.user_id = shared_tasks.assignee_id
    )
  );

drop policy if exists shared_checklists_select on public.shared_checklists;
create policy shared_checklists_select on public.shared_checklists
  for select to authenticated
  using (public.is_workspace_member(workspace_id));

drop policy if exists shared_checklists_insert on public.shared_checklists;
create policy shared_checklists_insert on public.shared_checklists
  for insert to authenticated
  with check (
    public.is_workspace_member(workspace_id)
    and created_by = auth.uid()
  );

drop policy if exists shared_checklists_delete on public.shared_checklists;
create policy shared_checklists_delete on public.shared_checklists
  for delete to authenticated
  using (
    public.is_workspace_owner(workspace_id)
    or (public.is_workspace_member(workspace_id) and created_by = auth.uid())
  );

drop policy if exists shared_checklist_items_select on public.shared_checklist_items;
create policy shared_checklist_items_select on public.shared_checklist_items
  for select to authenticated
  using (public.is_workspace_member(workspace_id));

drop policy if exists shared_checklist_items_insert on public.shared_checklist_items;
create policy shared_checklist_items_insert on public.shared_checklist_items
  for insert to authenticated
  with check (
    public.is_workspace_member(workspace_id)
    and claimed_by is null
    and is_done = false
    and done_at is null
    and revision = 1
    and exists (
      select 1 from public.shared_checklists c
      where c.id = shared_checklist_items.checklist_id
        and c.workspace_id = shared_checklist_items.workspace_id
    )
  );

drop policy if exists shared_checklist_items_delete on public.shared_checklist_items;
create policy shared_checklist_items_delete on public.shared_checklist_items
  for delete to authenticated
  using (public.is_workspace_member(workspace_id));

-- RPCs (atomic operations)

create or replace function public.create_workspace(
  p_name text,
  p_kind text,
  p_display_name text,
  p_handle text
)
returns public.workspaces
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws public.workspaces;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  insert into public.workspaces (name, kind, owner_id)
  values (btrim(p_name), p_kind, auth.uid())
  returning * into v_ws;

  insert into public.workspace_members (workspace_id, user_id, role, display_name, handle)
  values (v_ws.id, auth.uid(), 'owner', btrim(p_display_name), lower(btrim(p_handle)));

  return v_ws;
end;
$$;

create or replace function public.create_workspace_invite(
  p_workspace_id uuid,
  p_ttl_hours integer default 168
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
  v_hash text;
  v_exp timestamptz;
  v_id uuid;
begin
  if not public.is_workspace_owner(p_workspace_id) then
    raise exception 'Owner permission required' using errcode = '42501';
  end if;
  if p_ttl_hours < 1 or p_ttl_hours > 720 then
    raise exception 'Invalid expiry hours' using errcode = '22023';
  end if;
  v_code := upper(encode(extensions.gen_random_bytes(8), 'hex'));
  v_hash := encode(extensions.digest(v_code, 'sha256'), 'hex');
  v_exp := statement_timestamp() + make_interval(hours => p_ttl_hours);

  insert into public.workspace_invitations (workspace_id, code_hash, created_by, expires_at)
  values (p_workspace_id, v_hash, auth.uid(), v_exp)
  returning id into v_id;

  return jsonb_build_object('id', v_id, 'code', v_code, 'expires_at', v_exp);
end;
$$;

create or replace function public.preview_workspace_invite(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_hash text;
  v_inv public.workspace_invitations;
  v_ws public.workspaces;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  v_hash := encode(extensions.digest(upper(btrim(p_code)), 'sha256'), 'hex');
  select * into v_inv
  from public.workspace_invitations
  where code_hash = v_hash;

  if not found then
    raise exception 'Invitation not found' using errcode = 'P0002';
  end if;
  select * into v_ws from public.workspaces where id = v_inv.workspace_id;

  return jsonb_build_object(
    'workspace_name', v_ws.name,
    'kind', v_ws.kind,
    'status', case when v_inv.status = 'active' and v_inv.expires_at < statement_timestamp() then 'expired' else v_inv.status end,
    'expires_at', v_inv.expires_at
  );
end;
$$;

create or replace function public.respond_workspace_invite(
  p_code text,
  p_accept boolean,
  p_display_name text,
  p_handle text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_hash text;
  v_inv public.workspace_invitations;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  v_hash := encode(extensions.digest(upper(btrim(p_code)), 'sha256'), 'hex');
  select * into v_inv
  from public.workspace_invitations
  where code_hash = v_hash
  for update;

  if not found then
    raise exception 'Invitation not found' using errcode = 'P0002';
  end if;
  if v_inv.status <> 'active' or v_inv.expires_at < statement_timestamp() then
    raise exception 'Invitation is no longer valid' using errcode = '42501';
  end if;

  if not p_accept then
    update public.workspace_invitations
    set status = 'declined'
    where id = v_inv.id;
    return jsonb_build_object('status', 'declined');
  end if;

  if exists (
    select 1 from public.workspace_members
    where workspace_id = v_inv.workspace_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member' using errcode = '23505';
  end if;

  insert into public.workspace_members (workspace_id, user_id, role, display_name, handle)
  values (v_inv.workspace_id, auth.uid(), 'member', btrim(p_display_name), lower(btrim(p_handle)));

  update public.workspace_invitations
  set status = 'accepted', accepted_by = auth.uid()
  where id = v_inv.id;

  return jsonb_build_object('status', 'accepted', 'workspace_id', v_inv.workspace_id);
end;
$$;

create or replace function public.revoke_workspace_invite(p_invite_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ws uuid;
begin
  select workspace_id into v_ws
  from public.workspace_invitations
  where id = p_invite_id;

  if not found or not public.is_workspace_owner(v_ws) then
    raise exception 'Owner permission required' using errcode = '42501';
  end if;

  update public.workspace_invitations
  set status = 'revoked'
  where id = p_invite_id and status = 'active';
end;
$$;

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
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not (public.is_workspace_owner(p_workspace_id) or p_user_id = auth.uid()) then
    raise exception 'Permission denied' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.workspaces where id = p_workspace_id and owner_id = p_user_id
  ) then
    raise exception 'Workspace owner cannot be removed' using errcode = '42501';
  end if;
  delete from public.workspace_members
  where workspace_id = p_workspace_id and user_id = p_user_id;
end;
$$;

-- V2-13 negotiation state machine with optimistic revision guard.
create or replace function public.respond_shared_task(
  p_task_id uuid,
  p_expected_revision integer,
  p_action text,
  p_due_date date default null,
  p_due_at timestamptz default null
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
  if v_task.revision <> p_expected_revision then
    raise exception 'Task changed; refresh first' using errcode = '40001';
  end if;

  if p_action = 'accept' then
    if v_task.state <> 'pending' or v_task.assignee_id <> auth.uid() then
      raise exception 'Transition not allowed' using errcode = '42501';
    end if;
    update public.shared_tasks
    set state = 'accepted', revision = revision + 1, updated_at = statement_timestamp()
    where id = v_task.id returning * into v_task;

  elsif p_action = 'decline' then
    if v_task.state <> 'pending' or v_task.assignee_id <> auth.uid() then
      raise exception 'Transition not allowed' using errcode = '42501';
    end if;
    update public.shared_tasks
    set state = 'declined', revision = revision + 1, updated_at = statement_timestamp()
    where id = v_task.id returning * into v_task;

  elsif p_action = 'propose' then
    if v_task.state <> 'pending' or v_task.assignee_id <> auth.uid() then
      raise exception 'Transition not allowed' using errcode = '42501';
    end if;
    if p_due_date is not null and p_due_at is not null then
      raise exception 'Provide either date or timestamp' using errcode = '22023';
    end if;
    update public.shared_tasks
    set state = 'negotiating',
        proposed_due_date = p_due_date,
        proposed_due_at = p_due_at,
        revision = revision + 1,
        updated_at = statement_timestamp()
    where id = v_task.id returning * into v_task;

  elsif p_action = 'agree' then
    if v_task.state <> 'negotiating' or v_task.sender_id <> auth.uid() then
      raise exception 'Transition not allowed' using errcode = '42501';
    end if;
    update public.shared_tasks
    set state = 'accepted',
        due_date = proposed_due_date,
        due_at = proposed_due_at,
        proposed_due_date = null,
        proposed_due_at = null,
        revision = revision + 1,
        updated_at = statement_timestamp()
    where id = v_task.id returning * into v_task;

  elsif p_action = 'reject_suggestion' then
    if v_task.state <> 'negotiating' or v_task.sender_id <> auth.uid() then
      raise exception 'Transition not allowed' using errcode = '42501';
    end if;
    update public.shared_tasks
    set state = 'pending',
        proposed_due_date = null,
        proposed_due_at = null,
        revision = revision + 1,
        updated_at = statement_timestamp()
    where id = v_task.id returning * into v_task;

  elsif p_action = 'withdraw' then
    if v_task.state not in ('pending', 'negotiating') or v_task.sender_id <> auth.uid() then
      raise exception 'Transition not allowed' using errcode = '42501';
    end if;
    update public.shared_tasks
    set state = 'withdrawn',
        proposed_due_date = null,
        proposed_due_at = null,
        revision = revision + 1,
        updated_at = statement_timestamp()
    where id = v_task.id returning * into v_task;

  else
    raise exception 'Unknown action' using errcode = '22023';
  end if;

  return v_task;
end;
$$;

-- V2-14 assignee-only completion & Undo on accepted shared work.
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
  if v_task.state <> 'accepted' or v_task.assignee_id <> auth.uid() then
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

-- V2-15 atomic single-winner checklist claims.
create or replace function public.claim_checklist_item(p_item_id uuid)
returns public.shared_checklist_items
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.shared_checklist_items;
  v_updated public.shared_checklist_items;
  v_claimer_name text;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_item from public.shared_checklist_items where id = p_item_id for update;
  if not found or not public.is_workspace_member(v_item.workspace_id) then
    raise exception 'Item not found' using errcode = '42501';
  end if;

  update public.shared_checklist_items
  set claimed_by = auth.uid(),
      revision = revision + 1,
      updated_at = statement_timestamp()
  where id = p_item_id and claimed_by is null
  returning * into v_updated;

  if not found then
    select display_name into v_claimer_name
    from public.workspace_members
    where workspace_id = v_item.workspace_id and user_id = v_item.claimed_by;
    raise exception 'Already claimed by %', coalesce(v_claimer_name, 'another member')
      using errcode = '23505';
  end if;

  return v_updated;
end;
$$;

create or replace function public.release_checklist_item(p_item_id uuid)
returns public.shared_checklist_items
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.shared_checklist_items;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_item from public.shared_checklist_items where id = p_item_id for update;
  if not found or not public.is_workspace_member(v_item.workspace_id) then
    raise exception 'Item not found' using errcode = '42501';
  end if;
  if v_item.claimed_by <> auth.uid() then
    raise exception 'Only the claimer can release this item' using errcode = '42501';
  end if;

  update public.shared_checklist_items
  set claimed_by = null,
      is_done = false,
      done_at = null,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where id = p_item_id returning * into v_item;

  return v_item;
end;
$$;

create or replace function public.set_checklist_item_done(
  p_item_id uuid,
  p_done boolean
)
returns public.shared_checklist_items
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.shared_checklist_items;
begin
  if not public.is_non_anon_auth() then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_item from public.shared_checklist_items where id = p_item_id for update;
  if not found or not public.is_workspace_member(v_item.workspace_id) then
    raise exception 'Item not found' using errcode = '42501';
  end if;
  if v_item.claimed_by <> auth.uid() then
    raise exception 'Only the claimer can complete this item' using errcode = '42501';
  end if;

  update public.shared_checklist_items
  set is_done = p_done,
      done_at = case when p_done then statement_timestamp() else null end,
      revision = revision + 1,
      updated_at = statement_timestamp()
  where id = p_item_id returning * into v_item;

  return v_item;
end;
$$;

-- Lock down execute grants to authenticated users only.
revoke all on function public.is_non_anon_auth(), public.is_workspace_member(uuid),
  public.is_workspace_owner(uuid), public.create_workspace(text, text, text, text),
  public.create_workspace_invite(uuid, integer), public.preview_workspace_invite(text),
  public.respond_workspace_invite(text, boolean, text, text),
  public.revoke_workspace_invite(uuid), public.remove_workspace_member(uuid, uuid),
  public.respond_shared_task(uuid, integer, text, date, timestamptz),
  public.set_shared_task_done(uuid, integer, boolean),
  public.claim_checklist_item(uuid), public.release_checklist_item(uuid),
  public.set_checklist_item_done(uuid, boolean)
  from anon, public;

grant execute on function public.is_non_anon_auth(), public.is_workspace_member(uuid),
  public.is_workspace_owner(uuid), public.create_workspace(text, text, text, text),
  public.create_workspace_invite(uuid, integer), public.preview_workspace_invite(text),
  public.respond_workspace_invite(text, boolean, text, text),
  public.revoke_workspace_invite(uuid), public.remove_workspace_member(uuid, uuid),
  public.respond_shared_task(uuid, integer, text, date, timestamptz),
  public.set_shared_task_done(uuid, integer, boolean),
  public.claim_checklist_item(uuid), public.release_checklist_item(uuid),
  public.set_checklist_item_done(uuid, boolean)
  to authenticated;
