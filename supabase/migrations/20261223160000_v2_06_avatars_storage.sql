-- V2-06: Private owner-only profile photo storage (UNAPPLIED TO HOSTED — requires owner approval).
-- Bucket `avatars` is private (no public URLs), restricted to JPEG/PNG/WebP up to 5 MB.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set
  public = false,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

-- Owner-only profile photo pointer (separate from personal_tasks).
create table if not exists public.profile_avatars (
  user_id uuid primary key references auth.users (id) on delete cascade,
  object_path text not null check (
    object_path ~ ('^' || user_id::text || '/[A-Za-z0-9_-]{8,80}\.(jpg|png|webp)$')
  ),
  mime_type text not null check (mime_type in ('image/jpeg', 'image/png', 'image/webp')),
  updated_at timestamptz not null default statement_timestamp()
);

alter table public.profile_avatars enable row level security;
alter table public.profile_avatars force row level security;

revoke all on table public.profile_avatars from anon, public;
grant select, insert, update, delete on table public.profile_avatars to authenticated;
revoke update (user_id) on table public.profile_avatars from authenticated;

drop policy if exists profile_avatars_owner_all on public.profile_avatars;
create policy profile_avatars_owner_all on public.profile_avatars
  for all
  to authenticated
  using (
    auth.uid() = user_id
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  )
  with check (
    auth.uid() = user_id
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  );

create or replace function public.touch_profile_avatars()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := statement_timestamp();
  return new;
end;
$$;

drop trigger if exists profile_avatars_touch on public.profile_avatars;
create trigger profile_avatars_touch
  before update on public.profile_avatars
  for each row execute function public.touch_profile_avatars();

-- Storage policies: authenticated non-anonymous owners may manage only their own <uid>/ prefix.
drop policy if exists avatars_owner_select on storage.objects;
create policy avatars_owner_select on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  );

drop policy if exists avatars_owner_insert on storage.objects;
create policy avatars_owner_insert on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  );

drop policy if exists avatars_owner_update on storage.objects;
create policy avatars_owner_update on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  )
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  );

drop policy if exists avatars_owner_delete on storage.objects;
create policy avatars_owner_delete on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
    and coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) = false
  );
