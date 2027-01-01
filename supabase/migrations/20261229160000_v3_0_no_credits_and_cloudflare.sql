-- Kaamdown V3.0 — Additive compatibility migration (NEVER modifies 20261229120000_v3_groq_assistant.sql).
-- Purpose:
--   1. Move away from individual user daily credits toward shared app-wide provider limits.
--   2. Add separate opt-in consent for secondary Cloudflare Workers AI fallback processor.
--   3. Track anonymous provider usage/neurons and temporary outage cooldowns (zero user content).
--   4. Keep legacy columns on kaamdown_v3.accounts intact for backward compatibility during rollout.

alter table kaamdown_v3.accounts
  add column if not exists ai_fallback_consent boolean not null default false;

alter table kaamdown_v3.request_ledger
  add column if not exists provider text not null default 'groq'
    check (provider in ('groq', 'cloudflare')),
  add column if not exists fallback_used boolean not null default false,
  add column if not exists neurons_est integer not null default 0 check (neurons_est >= 0);

-- Temporary provider unavailability cache (anonymous operational state only).
create table if not exists kaamdown_v3.provider_cooldowns (
  provider text primary key check (provider in ('groq', 'cloudflare')),
  unavailable_until timestamptz,
  reason text,
  updated_at timestamptz not null default statement_timestamp()
);

revoke all on table kaamdown_v3.provider_cooldowns from public, anon, authenticated, service_role;
grant select, insert, update, delete on kaamdown_v3.provider_cooldowns to kaamdown_v3_worker;

alter table kaamdown_v3.provider_cooldowns enable row level security;
alter table kaamdown_v3.provider_cooldowns force row level security;

drop policy if exists v3_provider_cooldowns_worker on kaamdown_v3.provider_cooldowns;
create policy v3_provider_cooldowns_worker on kaamdown_v3.provider_cooldowns
  for all to kaamdown_v3_worker
  using (true)
  with check (true);

-- Widen provider_windows key check slightly for Cloudflare prefixed windows (e.g. cf:day:2026-12-29).
alter table kaamdown_v3.provider_windows
  add column if not exists provider text not null default 'groq'
    check (provider in ('groq', 'cloudflare'));

-- Seed cooldown rows harmlessly.
insert into kaamdown_v3.provider_cooldowns (provider, unavailable_until, reason)
values ('groq', null, null), ('cloudflare', null, null)
on conflict (provider) do nothing;
