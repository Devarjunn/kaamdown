-- Allow workspace members to post open-pool ("Anyone / All") tasks directly
-- with state = 'unassigned' and assignee_id = null so any member can claim
-- them atomically via public.claim_unassigned_task(uuid, integer).
-- Strictly preserves existing pending-assignment checks and forced RLS.

drop policy if exists shared_tasks_insert on public.shared_tasks;
create policy shared_tasks_insert on public.shared_tasks
  for insert to authenticated
  with check (
    public.is_workspace_member(workspace_id)
    and sender_id = (select auth.uid())
    and is_done = false
    and done_at is null
    and proposed_due_date is null
    and proposed_due_at is null
    and revision = 1
    and (
      (
        state = 'pending'
        and assignee_id is not null
        and exists (
          select 1
          from public.workspace_members target
          where target.workspace_id = shared_tasks.workspace_id
            and target.user_id = shared_tasks.assignee_id
        )
      )
      or (
        state = 'unassigned'
        and assignee_id is null
      )
    )
  );
