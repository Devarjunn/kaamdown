-- Kaamdown V3 Personal AI — private schema for Groq Free (openai/gpt-oss-20b).
-- Never expose kaamdown_v3 through the Supabase Data API.
-- Zero modifications to existing V1/V2/V2.5 tables, policies, or Shared data.

create schema if not exists kaamdown_v3;
revoke all on schema kaamdown_v3 from public, anon, authenticated, service_role;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'kaamdown_v3_worker') then
    create role kaamdown_v3_worker nologin noinherit;
  end if;
end $$;

grant kaamdown_v3_worker to postgres;
grant usage on schema kaamdown_v3 to kaamdown_v3_worker;

-- Per-account credit balance, time zone reset scheduling, and consent flags.
create table if not exists kaamdown_v3.accounts (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  time_zone text not null default 'Asia/Kolkata',
  pending_time_zone text,
  daily_limit smallint not null default 8 check (daily_limit between 0 and 8),
  remaining_credits smallint not null default 8 check (remaining_credits between 0 and 8),
  resets_at timestamptz not null,
  in_flight_key text,
  in_flight_until timestamptz,
  ai_context_consent boolean not null default false,
  ai_summary_consent boolean not null default false,
  evening_check_in boolean not null default false,
  updated_at timestamptz not null default statement_timestamp()
);

-- Operational metadata only (no transcripts, task titles, or AI responses).
create table if not exists kaamdown_v3.request_ledger (
  owner_id uuid not null references auth.users(id) on delete cascade,
  idempotency_key text not null check (char_length(idempotency_key) between 1 and 128),
  action text not null check (action in ('extract', 'assistant', 'summary', 'edit', 'plan', 'bulk')),
  weight smallint not null check (weight between 1 and 3),
  status text not null check (status in ('reserved', 'settled', 'refunded')),
  tokens_used integer not null default 0 check (tokens_used >= 0),
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null default (statement_timestamp() + interval '48 hours'),
  primary key (owner_id, idempotency_key)
);

-- Individually approved user memories (max 50 per account enforced in code + trigger).
create table if not exists kaamdown_v3.memories (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('preference', 'routine', 'goal', 'constraint')),
  fact text not null check (char_length(fact) between 1 and 240),
  created_at timestamptz not null default statement_timestamp(),
  updated_at timestamptz not null default statement_timestamp()
);

-- Optional 30-day rolling summaries (disabled by default; cleared on opt-out).
create table if not exists kaamdown_v3.summaries (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  summary text not null check (char_length(summary) between 1 and 600),
  created_at timestamptz not null default statement_timestamp(),
  expires_at timestamptz not null default (statement_timestamp() + interval '30 days')
);

-- Global Groq Free organization rate-limit counters (zero user content).
create table if not exists kaamdown_v3.provider_windows (
  window_key text primary key check (char_length(window_key) between 4 and 40),
  requests integer not null default 0 check (requests >= 0),
  tokens integer not null default 0 check (tokens >= 0),
  updated_at timestamptz not null default statement_timestamp()
);

create index if not exists idx_v3_ledger_owner_created
  on kaamdown_v3.request_ledger (owner_id, created_at desc);
create index if not exists idx_v3_ledger_expires
  on kaamdown_v3.request_ledger (expires_at);
create index if not exists idx_v3_memories_owner
  on kaamdown_v3.memories (owner_id, updated_at desc);
create index if not exists idx_v3_summaries_owner_expires
  on kaamdown_v3.summaries (owner_id, expires_at desc);

revoke all on all tables in schema kaamdown_v3 from public, anon, authenticated, service_role;
grant select, insert, update on kaamdown_v3.accounts to kaamdown_v3_worker;
grant select, insert, update, delete on kaamdown_v3.request_ledger to kaamdown_v3_worker;
grant select, insert, update, delete on kaamdown_v3.memories to kaamdown_v3_worker;
grant select, insert, delete on kaamdown_v3.summaries to kaamdown_v3_worker;
grant select, insert, update, delete on kaamdown_v3.provider_windows to kaamdown_v3_worker;

alter table kaamdown_v3.accounts enable row level security;
alter table kaamdown_v3.accounts force row level security;
alter table kaamdown_v3.request_ledger enable row level security;
alter table kaamdown_v3.request_ledger force row level security;
alter table kaamdown_v3.memories enable row level security;
alter table kaamdown_v3.memories force row level security;
alter table kaamdown_v3.summaries enable row level security;
alter table kaamdown_v3.summaries force row level security;
alter table kaamdown_v3.provider_windows enable row level security;
alter table kaamdown_v3.provider_windows force row level security;

-- Fail closed: missing/empty transaction owner_id matches zero rows.
create policy v3_accounts_own on kaamdown_v3.accounts
  for all to kaamdown_v3_worker
  using (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid))
  with check (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid));

create policy v3_ledger_own on kaamdown_v3.request_ledger
  for all to kaamdown_v3_worker
  using (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid))
  with check (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid));

create policy v3_memories_own on kaamdown_v3.memories
  for all to kaamdown_v3_worker
  using (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid))
  with check (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid));

create policy v3_summaries_own on kaamdown_v3.summaries
  for all to kaamdown_v3_worker
  using (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid))
  with check (owner_id = (select nullif(current_setting('kaamdown_v3.owner_id', true), '')::uuid));

-- Global anonymous counters only (no owner data).
create policy v3_provider_windows_worker on kaamdown_v3.provider_windows
  for all to kaamdown_v3_worker
  using (true)
  with check (true);

-- Enforce max 50 approved facts per owner atomically.
create or replace function kaamdown_v3.enforce_memory_cap()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_count integer;
begin
  select count(*) into v_count
  from kaamdown_v3.memories
  where owner_id = new.owner_id;
  if v_count >= 50 then
    raise exception 'Maximum of 50 saved memories reached' using errcode = '22023';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_v3_memory_cap on kaamdown_v3.memories;
create trigger trg_v3_memory_cap
  before insert on kaamdown_v3.memories
  for each row execute function kaamdown_v3.enforce_memory_cap();

-- Cleanup helper for inactive accounts (callable via pg_cron or scheduled task).
create or replace function kaamdown_v3.purge_expired()
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_summaries integer;
  v_ledger integer;
begin
  delete from kaamdown_v3.summaries where expires_at <= statement_timestamp();
  get diagnostics v_summaries = row_count;
  delete from kaamdown_v3.request_ledger where expires_at <= statement_timestamp();
  get diagnostics v_ledger = row_count;
  delete from kaamdown_v3.provider_windows where updated_at < statement_timestamp() - interval '3 days';
  return jsonb_build_object('summaries_deleted', v_summaries, 'ledger_deleted', v_ledger);
end;
$$;
