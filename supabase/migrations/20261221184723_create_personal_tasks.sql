-- V1-03. A personal task belongs to exactly one Supabase Auth account.
-- Keep all client access closed until the owner policy is installed.
begin;

create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid()
    references auth.users (id) on delete restrict,
  title text not null,
  notes text,
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp(),
  completed_at timestamptz,
  due_at timestamptz,
  due_date date,
  status text not null default 'open',
  source text not null default 'manual',
  original_language text,

  constraint tasks_title_has_text check (title ~ '[^[:space:]]'),
  constraint tasks_valid_status check (status in ('open', 'done', 'dropped', 'rescheduled')),
  constraint tasks_valid_source check (source in ('manual', 'voice', 'text', 'ai_suggested')),
  constraint tasks_language_has_text check (
    original_language is null or original_language ~ '[^[:space:]]'
  ),
  -- Both null means no deadline. A calendar day never implies midnight.
  constraint tasks_one_deadline_kind check (due_date is null or due_at is null),
  constraint tasks_completion_matches_status check (
    (status = 'done') = (completed_at is not null)
  )
);

alter table public.tasks enable row level security;
alter table public.tasks force row level security;
revoke all privileges on table public.tasks from public, anon, authenticated, service_role;

comment on column public.tasks.due_at is
  'Exact deadline as an instant. Send an explicit UTC offset or Z.';
comment on column public.tasks.due_date is
  'Calendar day without a clock time. Keep this day unchanged across time zones.';

-- The first index also covers owner lookups for tasks without deadlines.
create index tasks_owner_due_at_idx on public.tasks (user_id, due_at);
create index tasks_owner_due_date_idx on public.tasks (user_id, due_date)
  where due_date is not null;

-- The database clock owns the audit fields. Editing a finished task must
-- preserve the original completion time until the task leaves done.
create function public.maintain_personal_task_fields()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := statement_timestamp();

  if tg_op = 'INSERT' then
    new.created_at := new.updated_at;
  else
    if new.user_id is distinct from old.user_id then
      raise exception 'A personal task cannot change owners.' using errcode = '42501';
    end if;
    new.created_at := old.created_at;
  end if;

  if new.status <> 'done' then
    new.completed_at := null;
  elsif tg_op = 'INSERT' then
    new.completed_at := new.updated_at;
  elsif old.status = 'done' then
    new.completed_at := old.completed_at;
  else
    new.completed_at := new.updated_at;
  end if;

  return new;
end;
$$;

revoke all privileges on function public.maintain_personal_task_fields()
  from public, anon, authenticated, service_role;

create trigger maintain_personal_task_fields
before insert or update on public.tasks
for each row execute function public.maintain_personal_task_fields();

commit;
