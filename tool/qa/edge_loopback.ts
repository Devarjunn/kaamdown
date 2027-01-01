// Disposable local Supabase only. This script owns the isolated provider counters.
import { checkDatabase } from "./database_checks.ts";
import postgres from "postgres";
import { handleRequest } from "../../supabase/functions/kaamdown-v3/index.ts";

const origin = Deno.env.get("SUPABASE_URL");
const dbUrl = Deno.env.get("SUPABASE_DB_URL") ?? "";
const key = Deno.env.get("SUPABASE_ANON_KEY");
if (
  Deno.env.get("KAAMDOWN_QA") !== "kaam-qa-d56c" || !key ||
  origin !== "http://127.0.0.1:56321" || new URL(dbUrl).host !== "127.0.0.1:56322"
) {
  throw Error("Requires the disposable QA stack");
}
const db = postgres(dbUrl, { prepare: false, max: 2 });
const realFetch = globalThis.fetch;
const addr = "http://127.0.0.1:56339";
const server = Deno.serve({ hostname: "127.0.0.1", port: 56339, onListen() {} }, handleRequest);
let checks = 0;
const failed: string[] = [];
function check(ok: boolean, name: string) {
  checks++;
  if (!ok) {
    failed.push(name);
    console.error("FAIL", name);
  }
}
async function signup() {
  const res = await realFetch(origin + "/auth/v1/signup", {
    method: "POST",
    headers: { apikey: key!, "Content-Type": "application/json" },
    body: JSON.stringify({
      email: "qa-" + crypto.randomUUID() + "@example.com",
      password: crypto.randomUUID(),
    }),
  });
  const obj = await res.json();
  if (!obj.access_token) throw Error("Local signup failed " + res.status);
  return { token: String(obj.access_token), id: String(obj.user.id) };
}
let groq = 200, cf = 200, primaryCalls = 0, fallbackCalls = 0, last = "";
const defaultReply = { message: "Ready", tasks: [{ draft_id: "d", title: "Test" }] };
let providerReply: Record<string, unknown> = defaultReply;
globalThis.fetch = (request, init) => {
  const host = new URL(request instanceof Request ? request.url : String(request)).hostname;
  if (host === "127.0.0.1") return realFetch(request, init);
  if (host !== "api.groq.com" && host !== "api.cloudflare.com") throw Error("Unexpected host");
  const primary = host === "api.groq.com";
  if (primary) primaryCalls++;
  else fallbackCalls++;
  last = String(init?.body);
  const status = primary ? groq : cf;
  if (status === 400) groq = 200;
  return Promise.resolve(Response.json(
    status === 200
      ? {
        choices: [{
          message: {
            content: JSON.stringify(providerReply),
          },
        }],
        usage: { total_tokens: 320 },
      }
      : { error: { code: "json_validate_failed" } },
    { status },
  ));
};
for (const name of ["GROQ_API_KEY", "CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN"]) {
  Deno.env.set(name, "test-only");
}
Deno.env.set("AI_KILL_SWITCH", "false");
async function call(
  token: string,
  path: string,
  data?: unknown,
  method = data === undefined ? "GET" : "POST",
) {
  const res = await realFetch(addr + "/kaamdown-v3/v1/" + path, {
    method,
    headers: { authorization: "Bearer " + token, "content-type": "application/json" },
    body: typeof data === "string" ? data : JSON.stringify(data),
  });
  return { status: res.status, body: res.status === 204 ? {} : await res.json() };
}
const input = () => ({
  text: "Plan a walk",
  local_date: "2026-12-29",
  local_time: "15:21",
  idempotency_key: crypto.randomUUID(),
});
async function resetLimits() {
  await db`delete from kaamdown_v3.provider_windows`;
  await db`update kaamdown_v3.provider_cooldowns set unavailable_until=null`;
}
try {
  // The counter boundary tests require an otherwise disposable project.
  const unexpected = await db`select 1 from auth.users
    where email is null or email !~ '^(qa-[a-f0-9-]+|planner-[0-9]+)@example[.]com$' limit 1`;
  if (unexpected.length) throw Error("Unexpected users on the local stack, refusing fixtures");
  const { token: a, id } = await signup();
  const other = await signup();
  const { token: b } = other;
  if (!Deno.args.includes("--gateway-only")) {
    await checkDatabase(origin, key, { token: a, id }, other, check);
  }
  await resetLimits();
  check((await call(a, "assistant", undefined, "OPTIONS")).status === 204, "preflight");
  check((await call("invalid", "availability")).status === 401, "invalid session");
  check((await call(a, "unknown")).status === 404, "unknown route");
  const cold = await Promise.all(Array.from({ length: 6 }, () => call(a, "availability")));
  check(cold.every((r) => r.status === 200 && r.body.available), "parallel first use");
  check((await call(a, "usage")).status === 200, "legacy alias");
  for (
    const [path, body] of [
      ["consent", { ai_context_consent: "yes" }],
      ["memory", { kind: "unknown", fact: "x" }],
      ["extract", "{"],
      ["assistant", { ...input(), local_date: "2027-02-29" }],
      ["extract", { ...input(), local_time: "24:00" }],
      ["extract", { ...input(), time_zone: "Mars/Test" }],
      ["assistant", {
        ...input(),
        tasks: [{ ref: "t1", title: "one" }, { ref: "t1", title: "two" }],
      }],
      ["assistant", { ...input(), audio: "forbidden" }],
    ] as const
  ) check((await call(a, path, body)).status === 400, "invalid " + path + " " + checks);
  check((await call(a, "memory?id=bad", undefined, "DELETE")).status === 400, "invalid memory id");
  check(primaryCalls === 0, "no billing on invalid input");
  await resetLimits();
  const fact = await call(a, "memory", { kind: "goal", fact: "synthetic fact" });
  check(fact.status === 201, "save memory");
  check((await call(b, "memory")).body.memories?.length === 0, "memory owner RLS");
  await call(b, "memory?id=" + fact.body.id, undefined, "DELETE");
  check((await call(a, "memory")).body.memories?.length === 1, "cross-owner delete blocked");
  const prompt = {
    ...input(),
    tasks: [{ ref: "t1", title: "private task" }],
    recent_turns: [{ role: "user", text: "private turn" }],
  };
  check((await call(a, "assistant", prompt)).status === 200, "assistant");
  check(
    !last.includes("private task") && !last.includes("private turn") &&
      !last.includes("synthetic fact"),
    "context off",
  );
  check((await call(a, "assistant", prompt)).status === 409, "duplicate settled");
  await call(a, "consent", { ai_context_consent: true, ai_summary_consent: true });
  await db`insert into kaamdown_v3.summaries(owner_id,summary,expires_at) values
   (${id},'valid summary',now()+interval '1 day'),(${id},'expired summary',now()-interval '1 day')`;
  await call(a, "assistant", { ...prompt, ...input() });
  check(
    ["private task", "private turn", "synthetic fact", "valid summary"].every((t) =>
      last.includes(t)
    ) && !last.includes("expired summary"),
    "approved context + summary expiry",
  );
  await call(a, "consent", { ai_summary_consent: false });
  check(
    (await db`select 1 from kaamdown_v3.summaries where owner_id=${id}`).length === 0,
    "consent withdrawal",
  );
  const win =
    await db`select requests,tokens from kaamdown_v3.provider_windows where window_key like 'day:%'`;
  check(win[0]?.requests === 2 && win[0]?.tokens === 640, "actual tokens settled");
  await resetLimits();
  const draft = { ...defaultReply.tasks[0], date_expression: "tomorrow", time: "07:00" };
  providerReply = { message: "Draft", tasks: [draft] };
  const ambiguous = await call(a, "extract", { ...input(), text: "Call the shop tomorrow at 7." });
  const card = ambiguous.body.reply?.tasks[0];
  check(
    card?.time === null && card.clarifications[0]?.options.join() === "07:00,19:00",
    "time ambiguity reaches review",
  );
  providerReply = { message: "Draft", tasks: [{ ...draft, date_expression: null, time: "09:00" }] };
  const morning = await call(a, "extract", {
    ...input(),
    text: "Kal subah 9 baje library jana hai, alarm laga dena.",
    spoken_locale: "hi-IN",
  });
  const alarm = morning.body.reply?.tasks[0];
  check(
    alarm?.reminder_type === "alarm" && alarm.date_expression === "tomorrow",
    "Hinglish alarm reaches review",
  );
  providerReply = { message: "Draft", tasks: [{ ...draft, time: "16:00" }] };
  const edit = {
    ...input(),
    intent: "edit",
    text: "Move Pack telescope to tomorrow at 4 PM.",
    tasks: [{ ref: "t1", title: "Pack telescope" }],
  };
  const move = (await call(a, "assistant", edit)).body.reply;
  check(
    !move?.tasks.length && move?.proposals[0]?.task_ref === "t1" &&
      move.proposals[0].change.action === "reschedule" && move.proposals[0].change.time === "16:00",
    "edit preserves existing reference",
  );
  const denied = (await call(b, "assistant", edit)).body.reply;
  check(
    denied?.tasks.length === 0 && !denied.proposals.length &&
      !JSON.parse(last).messages[1].content.includes('"ref":"t1"'),
    "no edit or duplicate without context consent",
  );
  providerReply = {
    message: "I have deleted it.",
    proposals: [{ task_ref: "t1", change: { action: "complete" } }],
  };
  const remove = (await call(a, "assistant", {
    ...edit,
    ...input(),
    text: "Delete Pack telescope from my list.",
    intent: "assistant",
  })).body.reply;
  check(
    remove?.proposals.length === 0 && !remove.tasks.length && !remove.message.includes("deleted"),
    "deletion cannot substitute completion",
  );
  providerReply = defaultReply;
  await db`insert into kaamdown_v3.memories(owner_id,kind,fact) select ${id},'goal','fixture '||n from generate_series(1,49) n`;
  check((await call(a, "memory", { kind: "goal", fact: "overflow" })).status === 409, "memory cap");
  await call(a, "memory?id=" + fact.body.id, undefined, "DELETE");
  check((await call(a, "memory")).body.memories?.length === 49, "owner delete");
  Deno.env.set("AI_KILL_SWITCH", "true");
  check(
    !(await call(a, "availability")).body.available &&
      (await call(a, "extract", input())).status === 503,
    "kill switch",
  );
  Deno.env.set("AI_KILL_SWITCH", "false");
  await resetLimits();
  const dupe = input();
  const race = await Promise.all([call(a, "extract", dupe), call(a, "extract", dupe)]);
  check(race.map((r) => r.status).sort().join() === "200,409", "concurrent duplicate");
  await db`insert into kaamdown_v3.request_ledger(owner_id,idempotency_key,action,weight,status,created_at)
    values (${id},'stale','extract',1,'reserved',now()-interval '10 minutes')`;
  check(
    (await call(a, "extract", { ...input(), idempotency_key: "stale" })).status === 200,
    "stale lease",
  );
  await resetLimits();
  groq = 400;
  check((await call(a, "extract", input())).status === 200, "strict format retry");
  check(
    (await db`select requests from kaamdown_v3.provider_windows where window_key like 'day:%'`)[0]
      ?.requests === 2,
    "retry counted",
  );
  groq = 429;
  check(
    (await call(a, "extract", input())).status === 429 && fallbackCalls === 0,
    "fallback requires consent",
  );
  check(!(await call(a, "availability")).body.available, "cooldown excludes unapproved secondary");
  await call(a, "consent", { ai_fallback_consent: true });
  check((await call(a, "extract", input())).body.provider === "cloudflare", "approved secondary");
  cf = 429;
  check(
    (await call(a, "extract", input())).status === 429 &&
      !(await call(a, "availability")).body.available,
    "secondary cooldown",
  );
  await resetLimits();
  groq = 200;
  cf = 200;
  await call(b, "consent", { ai_fallback_consent: true });
  await call(a, "extract", input());
  check(
    (await db`select 1 from kaamdown_v3.provider_windows where provider='cloudflare'`).length === 0,
    "unused fallback free",
  );
  await db`update kaamdown_v3.provider_windows set requests=80 where window_key like 'day:%'`;
  const cfDay = "cf:day:" + new Date().toISOString().slice(0, 10);
  await db`insert into kaamdown_v3.provider_windows(window_key,provider,requests,tokens) values (${cfDay},'cloudflare',31,7750)`;
  const quota = await Promise.all([call(a, "extract", input()), call(b, "extract", input())]);
  check(quota.map((r) => r.status).sort().join() === "200,503", "one last fallback slot");
  check(!(await call(a, "availability")).body.available, "quotas reflected");
  check(
    (await db`select sum(requests)::int as count from kaamdown_v3.provider_windows where window_key like 'min:%'`)[
      0
    ].count === 1,
    "daily cap never burns minute slots",
  );
  check(
    (await db`select 1 from kaamdown_v3.request_ledger where owner_id=${id} and status='reserved'`)
      .length === 0,
    "no dangling lease",
  );
  console.log(checks + " API assertions, " + failed.length + " failed");
} finally {
  await server.shutdown();
  await db.end();
  globalThis.fetch = realFetch;
}
Deno.exit(failed.length ? 1 : 0);
