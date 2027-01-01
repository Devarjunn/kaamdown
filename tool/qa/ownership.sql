-- Run via psql on the disposable QA database, after the synthetic users are created.
\set ON_ERROR_STOP on
begin;
set local statement_timeout = '10s';
do $$
declare
  a uuid;
  b uuid;
begin
  select min(id::text)::uuid, max(id::text)::uuid into a,b
  from auth.users where email like 'qa-%@example.com';
  if a is null or a=b then raise exception 'Need two disposable users'; end if;
  perform set_config('qa.a',a::text,true);
  perform set_config('qa.b',b::text,true);
  if has_schema_privilege('authenticated','kaamdown_v3','USAGE')
    or has_schema_privilege('anon','kaamdown_v3','USAGE')
    or has_table_privilege('anon','public.tasks','SELECT')
    or has_column_privilege('authenticated','public.tasks','user_id','UPDATE')
    or has_column_privilege('authenticated','public.tasks','completed_at','UPDATE')
    or has_table_privilege('kaamdown_v3_worker','public.tasks','UPDATE')
  then raise exception 'Unexpected database privilege'; end if;
  if exists (select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where (n.nspname='kaamdown_v3' or (n.nspname='public' and c.relname='tasks'))
      and c.relkind='r' and not(c.relrowsecurity and c.relforcerowsecurity))
  then raise exception 'Missing forced row-level security'; end if;
end $$;
set local role kaamdown_v3_worker;
do $$
declare
  a uuid:=current_setting('qa.a')::uuid;
  b uuid:=current_setting('qa.b')::uuid;
  count_rows int;
begin
  if exists(select 1 from kaamdown_v3.accounts) then raise exception 'Missing owner exposed account'; end if;
  perform set_config('kaamdown_v3.owner_id',a::text,true);
  insert into kaamdown_v3.summaries(owner_id,summary,expires_at)
    values(a,'expired fixture',now()-interval '1 day'),(a,'active fixture',now()+interval '1 day');
  insert into kaamdown_v3.request_ledger(owner_id,idempotency_key,action,weight,status,expires_at)
    values(a,'qa-expired','extract',1,'settled',now()-interval '1 hour');
  insert into kaamdown_v3.provider_windows(window_key,updated_at) values('qa-old',now()-interval '4 days');
  perform kaamdown_v3.purge_expired();
  if exists(select 1 from kaamdown_v3.summaries where summary='expired fixture')
    or exists(select 1 from kaamdown_v3.request_ledger where idempotency_key='qa-expired')
    or exists(select 1 from kaamdown_v3.provider_windows where window_key='qa-old')
    or not exists(select 1 from kaamdown_v3.summaries where summary='active fixture')
  then raise exception 'Expiry boundary'; end if;
  perform set_config('kaamdown_v3.owner_id',b::text,true);
  if exists(select 1 from kaamdown_v3.summaries where owner_id=a)
    or exists(select 1 from kaamdown_v3.accounts where owner_id=a)
    or exists(select 1 from kaamdown_v3.memories where owner_id=a)
    or exists(select 1 from kaamdown_v3.request_ledger where owner_id=a)
  then raise exception 'Owner isolation'; end if;
  delete from kaamdown_v3.summaries where owner_id=a;
  get diagnostics count_rows = row_count;
  if count_rows <> 0 then raise exception 'Cross-owner delete'; end if;
  begin
    insert into kaamdown_v3.summaries(owner_id,summary) values (a,'blocked');
    raise exception 'Cross-owner insert';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;
