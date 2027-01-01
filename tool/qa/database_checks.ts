// Exercise the public client endpoints using disposable GoTrue sessions.
type User = { token: string; id: string };
export async function checkDatabase(
  origin: string,
  key: string,
  a: User,
  b: User,
  check: (ok: boolean, name: string) => void,
) {
  const headers = (user?: User) => ({
    apikey: key,
    ...(user ? { authorization: "Bearer " + user.token } : {}),
  });
  async function rest(
    user: User | undefined,
    path: string,
    body?: unknown,
    method = body ? "POST" : "GET",
  ) {
    const res = await fetch(origin + "/rest/v1/" + path, {
      method,
      headers: {
        ...headers(user),
        "content-type": "application/json",
        prefer: "return=representation",
      },
      body: JSON.stringify(body),
    });
    const raw = await res.text();
    const data = raw ? JSON.parse(raw) : null;
    return { ok: res.ok, status: res.status, data };
  }
  const rpc = (u: User, name: string, body: unknown) => rest(u, "rpc/" + name, body);
  const task = await rest(a, "tasks", { title: "Private" });
  check(task.ok && task.data[0].user_id === a.id, "owner default");
  check(!(await rest(undefined, "tasks")).ok, "anonymous denied");
  check(!(await rest(b, "tasks", { title: "Cross", user_id: a.id })).ok, "owner assignment denied");
  const row = "tasks?id=eq." + task.data[0].id;
  check((await rest(b, row)).data.length === 0, "other owner invisible");
  check(
    (await rest(b, row, { title: "Changed" }, "PATCH")).data.length === 0,
    "other owner cannot edit",
  );
  check((await rest(b, row, undefined, "DELETE")).data.length === 0, "other owner cannot delete");
  check(
    !(await rest(a, "tasks", [{ title: "Rollback" }, { title: " " }])).ok &&
      (await rest(a, "tasks")).data.length === 1,
    "batch rollback",
  );
  check(
    !(await rest(a, "tasks", {
      title: "Ambiguous",
      due_date: "2027-01-12",
      due_at: "2027-01-12T12:00:00Z",
    })).ok,
    "one deadline",
  );
  check(!(await rest(a, row, { created_at: "2000-01-01" }, "PATCH")).ok, "creation time read-only");
  const update = () =>
    rest(a, row + "&updated_at=eq." + encodeURIComponent(task.data[0].updated_at), {
      status: "done",
    }, "PATCH");
  const changes = (await Promise.all([update(), update()])).flatMap((r) => r.data);
  check(changes.length === 1 && !!changes[0].completed_at, "one concurrent edit and trigger");
  check(
    (await rest(a, row, { status: "open" }, "PATCH")).data[0].completed_at === null,
    "reopen clears completion",
  );
  const created = await rpc(a, "create_workspace", {
    p_name: "QA team",
    p_kind: "team",
    p_display_name: "Owner",
    p_handle: "owner",
  });
  const ws = { p_workspace_id: created.data.id };
  check(created.ok && !!ws.p_workspace_id, "create group");
  check((await rest(b, "workspaces")).data.length === 0, "no group before invite");
  const invite = await rpc(a, "create_workspace_invite", ws);
  const code = { p_code: invite.data.code };
  check(
    (await rpc(b, "preview_workspace_invite", code)).data.status === "active",
    "preview invite",
  );
  const join = () =>
    rpc(b, "respond_workspace_invite", {
      ...code,
      p_accept: true,
      p_display_name: "Member",
      p_handle: "member",
    });
  check((await join()).ok && !(await join()).ok, "single-use invite");
  check(
    !(await rpc(b, "delete_workspace", ws)).ok && !(await rpc(b, "create_workspace_invite", ws)).ok,
    "member restrictions",
  );
  check((await rest(b, "workspace_members")).data.length === 2, "member list");
  const group = { workspace_id: ws.p_workspace_id };
  const alias = (n: number) =>
    rest(a, "workspace_member_aliases", {
      ...group,
      viewer_id: a.id,
      target_user_id: b.id,
      alias: "Name " + n,
    });
  const aliases = await Promise.all(Array.from({ length: 6 }, (_, i) => alias(i)));
  check(aliases.filter((r) => r.ok).length === 5, "five aliases under contention");
  check((await rest(b, "workspace_member_aliases")).data.length === 0, "private aliases");
  const png = Uint8Array.from(
    atob(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=",
    ),
    (c) => c.charCodeAt(0),
  );
  async function storage(u: User, path: string, method = "GET", mime = "image/png") {
    const res = await fetch(origin + "/storage/v1/object/" + path, {
      method,
      headers: { ...headers(u), "Content-Type": mime },
      body: method === "POST" ? png : undefined,
    });
    await res.arrayBuffer();
    return res.ok;
  }
  const avatar = "avatars/" + a.id + "/testimage.png";
  check(await storage(a, avatar, "POST") && await storage(a, avatar), "avatar upload and read");
  check(!(await storage(b, avatar)) && !(await storage(b, avatar + "2", "POST")), "private avatar");
  check(!(await storage(a, avatar + "3", "POST", "text/plain")), "avatar MIME restriction");
  check(await storage(a, avatar, "DELETE"), "avatar delete");
  const file = ws.p_workspace_id + "/testlogo.png";
  const logo = "workspace-logos/" + file;
  check(!(await storage(b, logo, "POST")) && await storage(a, logo, "POST"), "owner logo write");
  check(!(await storage(b, logo)), "unattached logo stays hidden");
  check(
    (await rpc(a, "set_workspace_logo", { ...ws, p_logo_path: file, p_mime_type: "image/png" }))
      .ok,
    "owner attaches logo",
  );
  check(await storage(b, logo), "member logo read");
  const assign = (user: User, target: User) =>
    rest(user, "shared_tasks", {
      ...group,
      sender_id: user.id,
      assignee_id: target.id,
      title: "Team",
    });
  const assigned = await assign(a, b);
  check(
    assigned.ok &&
      (await rpc(b, "respond_shared_task", {
        p_task_id: assigned.data[0].id,
        p_expected_revision: 1,
        p_action: "accept",
      })).ok,
    "accept task",
  );
  const list = await rest(a, "shared_checklists", {
    ...group,
    created_by: a.id,
    title: "Checklist",
  });
  const item = await rest(a, "shared_checklist_items", {
    ...group,
    checklist_id: list.data[0].id,
    title: "Item",
  });
  check((await rpc(b, "claim_checklist_item", { p_item_id: item.data[0].id })).ok, "claim item");
  const preview = () => rpc(b, "preview_workspace_departure", ws);
  const before = await preview();
  await assign(a, b);
  await assign(b, a);
  const leave = (digest: string) =>
    rpc(b, "leave_or_remove_workspace_member", { ...ws, p_expected_digest: digest });
  check(!(await leave(before.data.digest)).ok, "stale departure preview");
  const after = (await preview()).data;
  check(
    after.released_claims_count === 1 && after.unassigned_tasks_count === 1 &&
      after.closed_requests_count === 2,
    "preview counts",
  );
  check((await leave(after.digest)).ok, "member exit");
  check(
    (await rest(b, "workspace_members")).data.length === 0 && !(await storage(b, logo)),
    "access revoked",
  );
  check(
    (await rest(a, "shared_tasks")).data.map((t: { state: string }) => t.state).sort().join() ===
      "declined,unassigned,withdrawn",
    "requests closed and work returned",
  );
  check((await rest(a, "shared_checklist_items")).data[0].claimed_by === null, "claim returned");
  check((await rest(a, "workspace_member_aliases")).data.length === 0, "aliases removed");
  code.p_code = (await rpc(a, "create_workspace_invite", ws)).data.code;
  await join();
  const transfer = () => rpc(a, "request_ownership_transfer", { ...ws, p_to_user_id: b.id });
  const respond = (user: User, id: string, accept: boolean) =>
    rpc(user, "respond_ownership_transfer", { p_transfer_id: id, p_accept: accept });
  const first = (await transfer()).data.id;
  check(
    !(await respond(a, first, true)).ok && (await respond(b, first, false)).ok,
    "transfer consent and rejection",
  );
  const second = (await transfer()).data.id;
  check(
    (await respond(b, second, true)).ok && !(await rpc(a, "delete_workspace", ws)).ok,
    "accepted transfer changes privileges",
  );
  check(await storage(b, logo, "DELETE"), "new owner logo removal");
  check(
    (await rpc(b, "preview_workspace_deletion", ws)).ok &&
      (await rpc(b, "delete_workspace", ws)).ok,
    "preview and delete group",
  );
  check((await rest(a, row)).data[0].title === "Private", "private task unaffected");
}
