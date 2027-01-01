-- V1-03. Apply after create_personal_tasks. No shared access in this policy.
begin;

-- Supabase anonymous sign-ins can also use the authenticated database role.
-- Require a permanent account and check both the existing and proposed owner.
create policy personal_tasks_owner_only
on public.tasks
for all
to authenticated
using (
  user_id = (select auth.uid())
  and (select auth.jwt() ->> 'is_anonymous') = 'false'
)
with check (
  user_id = (select auth.uid())
  and (select auth.jwt() ->> 'is_anonymous') = 'false'
);

-- Clients can omit user_id on insert. Its default is the signed-in user.
-- Keep IDs and audit timestamps out of client writes and ownership out of edits.
grant select, delete on table public.tasks to authenticated;
grant insert (user_id, title, notes, due_at, due_date, status, source, original_language)
  on table public.tasks to authenticated;
grant update (title, notes, due_at, due_date, status, source, original_language)
  on table public.tasks to authenticated;

commit;
