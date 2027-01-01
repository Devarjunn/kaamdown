import { createClient } from "@supabase/supabase-js";
import { z } from "zod";
import postgres from "postgres";
import { callCloudflareStructured } from "./cloudflare.ts";
import {
  AiAction,
  AssistantRequestSchema,
  ConsentWriteSchema,
  ExtractRequestSchema,
  HttpProblem,
  MemoryWriteSchema,
  SHARED_PROVIDER_LIMITS,
  isValidTimeZone,
} from "./contracts.ts";
import { callGroqStructured } from "./groq.ts";
import { ProviderId, dispatchWithFallback } from "./providers.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, PATCH, DELETE, OPTIONS",
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

function groqWindowKeys(now: Date): { minKey: string; dayKey: string } {
  const iso = now.toISOString();
  return {
    dayKey: `day:${iso.slice(0, 10)}`,
    minKey: `min:${iso.slice(0, 16)}`,
  };
}

function cloudflareDayKey(now: Date): string {
  return `cf:day:${now.toISOString().slice(0, 10)}`;
}

async function verifyOwner(req: Request): Promise<string> {
  const authHeader = req.headers.get("authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    throw new HttpProblem(401, "Sign in required.", "unauthenticated");
  }
  const token = authHeader.slice(7).trim();
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  if (!url || !key) {
    throw new HttpProblem(503, "Auth verification is not configured.", "auth_unconfigured");
  }
  const client = createClient(url, key, { auth: { persistSession: false } });
  const { data, error } = await client.auth.getUser(token);
  if (error || !data.user?.id || data.user.is_anonymous) {
    throw new HttpProblem(401, "Invalid or expired session.", "unauthenticated");
  }
  return data.user.id;
}

const dbUrl = Deno.env.get("SUPABASE_DB_URL");
const sql = dbUrl ? postgres(dbUrl, { prepare: false, max: 4 }) : null;

async function withOwnerTx<T>(
  ownerId: string,
  fn: (tx: postgres.TransactionSql) => Promise<T>,
): Promise<T> {
  if (!sql) {
    throw new HttpProblem(503, "AI storage is unavailable.", "db_unconfigured");
  }
  return (await sql.begin(async (tx) => {
    await tx`set local role kaamdown_v3_worker`;
    await tx`select set_config('kaamdown_v3.owner_id', ${ownerId}, true)`;
    return await fn(tx);
  })) as T;
}

async function ensureAccount(tx: postgres.TransactionSql, ownerId: string, now: Date) {
  await tx`
    insert into kaamdown_v3.accounts (owner_id, time_zone, resets_at)
    values (${ownerId}, 'Asia/Kolkata', ${new Date(now.getTime() + 86_400_000).toISOString()})
    on conflict (owner_id) do nothing
  `;
  const rows = await tx`
    select owner_id, time_zone, pending_time_zone, in_flight_key, in_flight_until,
           ai_context_consent, ai_summary_consent, ai_fallback_consent, evening_check_in
    from kaamdown_v3.accounts where owner_id = ${ownerId} for update
  `;
  return rows[0];
}

type Tx = postgres.TransactionSql;
function groqEstimate(planning: boolean) {
  const limits = SHARED_PROVIDER_LIMITS.groq;
  return planning ? limits.estTokensPlanning : limits.estTokensNormal;
}

function cfEstimate(planning: boolean) {
  const limits = SHARED_PROVIDER_LIMITS.cloudflare;
  return planning ? limits.estNeuronsPlanning : limits.estNeuronsNormal;
}

// Lock both windows in the same order. A rejected day must not consume a minute slot.
async function groqCapacity(tx: Tx, now: Date, planning: boolean, reserve: boolean) {
  const { dayKey, minKey } = groqWindowKeys(now);
  const limits = SHARED_PROVIDER_LIMITS.groq;
  const estimate = groqEstimate(planning);
  if (reserve) {
    await tx`insert into kaamdown_v3.provider_windows (window_key, provider)
      values (${dayKey}, 'groq'), (${minKey}, 'groq') on conflict do nothing`;
  }
  const windows = await tx`
    select window_key, requests, tokens from kaamdown_v3.provider_windows
    where window_key in (${dayKey},${minKey}) order by window_key for update`;
  for (const row of windows) {
    const day = row.window_key === dayKey;
    if (row.requests >= (day ? limits.rpdCap : limits.rpmCap) ||
        row.tokens + estimate > (day ? limits.tpdCap : limits.tpmCap)) return false;
  }
  if (reserve) {
    await tx`update kaamdown_v3.provider_windows set requests = requests + 1,
      tokens = tokens + ${estimate}, updated_at = statement_timestamp()
      where window_key in (${dayKey},${minKey})`;
  }
  return true;
}

async function cfCapacity(tx: Tx, now: Date, planning: boolean, reserve: boolean) {
  const estimate = cfEstimate(planning);
  const cap = SHARED_PROVIDER_LIMITS.cloudflare.dailyNeuronCap;
  const key = cloudflareDayKey(now);
  if (!reserve) {
    const rows = await tx`select tokens from kaamdown_v3.provider_windows where window_key = ${key}`;
    return (rows[0]?.tokens ?? 0) + estimate <= cap;
  }
  const updated = await tx`
    insert into kaamdown_v3.provider_windows as w (window_key,provider,requests,tokens)
    values (${key},'cloudflare',1,${estimate})
    on conflict (window_key) do update set requests = w.requests + 1,
      tokens = w.tokens + ${estimate}, updated_at = statement_timestamp()
    where w.tokens + ${estimate} <= ${cap}
    returning window_key`;
  return updated.length === 1;
}

async function isProviderCoolingDown(
  tx: postgres.TransactionSql,
  provider: ProviderId,
  now: Date,
): Promise<boolean> {
  const rows = await tx`
    select unavailable_until from kaamdown_v3.provider_cooldowns
    where provider = ${provider}
  `;
  if (rows.length === 0 || !rows[0].unavailable_until) return false;
  return new Date(rows[0].unavailable_until).getTime() > now.getTime();
}

async function setProviderCooldown(
  ownerId: string,
  provider: ProviderId,
  durationMs: number,
  reason: string,
  now: Date,
): Promise<void> {
  const until = new Date(now.getTime() + durationMs).toISOString();
  await withOwnerTx(ownerId, async (tx) => {
    await tx`
      insert into kaamdown_v3.provider_cooldowns (provider, unavailable_until, reason, updated_at)
      values (${provider}, ${until}, ${reason}, statement_timestamp())
      on conflict (provider) do update
        set unavailable_until = ${until},
            reason = ${reason},
            updated_at = statement_timestamp()
    `;
  });
}

async function reserveSharedCapacity(
  ownerId: string,
  idempotencyKey: string,
  action: AiAction,
  planning: boolean,
  now: Date,
): Promise<{
  aiContextConsent: boolean;
  aiSummaryConsent: boolean;
  aiFallbackConsent: boolean;
  groqAvailable: boolean;
  cfAvailable: boolean;
  memories: Array<{ kind: string; fact: string }>;
  summaries: string[];
}> {
  return await withOwnerTx(ownerId, async (tx) => {
    const acct = await ensureAccount(tx, ownerId, now);
    const existing = await tx`
      select status, created_at from kaamdown_v3.request_ledger
      where owner_id = ${ownerId} and idempotency_key = ${idempotencyKey}
    `;
    if (existing.length > 0) {
      if (existing[0].status === "settled") {
        throw new HttpProblem(409, "This request was already processed.", "duplicate_request");
      }
      if (existing[0].status === "reserved" &&
          new Date(existing[0].created_at).getTime() + 120_000 > now.getTime()) {
        throw new HttpProblem(409, "This request is already running.", "in_flight");
      }
    }

    // One in-flight operation per account (2-minute stale lease guard).
    const inFlightActive =
      acct.in_flight_until && new Date(acct.in_flight_until).getTime() > now.getTime();
    if (inFlightActive) {
      throw new HttpProblem(429, "Please wait for your current request to finish.", "concurrent_request");
    }

    // Check shared Groq Free app-wide windows (no per-user credits).
    const groqCooling = await isProviderCoolingDown(tx, "groq", now);
    const groqAvailable = !groqCooling && Boolean(Deno.env.get("GROQ_API_KEY")?.trim()) &&
      await groqCapacity(tx, now, planning, true);

    // Check shared Cloudflare Free daily neuron cap.
    const cfConfigured =
      Boolean(Deno.env.get("CLOUDFLARE_ACCOUNT_ID")?.trim()) &&
      Boolean(Deno.env.get("CLOUDFLARE_API_TOKEN")?.trim());
    const cfCooling = await isProviderCoolingDown(tx, "cloudflare", now);
    const cfAvailable = !cfCooling && cfConfigured && Boolean(acct.ai_fallback_consent) &&
      await cfCapacity(tx, now, planning, false);

    if (!groqAvailable && !cfAvailable) {
      throw new HttpProblem(503, "AI is unavailable right now.", "global_unavailable");
    }

    const until = new Date(now.getTime() + 120_000).toISOString();
    await tx`
      update kaamdown_v3.accounts
      set in_flight_key = ${idempotencyKey},
          in_flight_until = ${until},
          updated_at = statement_timestamp()
      where owner_id = ${ownerId}
    `;
    await tx`
      insert into kaamdown_v3.request_ledger (owner_id, idempotency_key, action, weight, status)
      values (${ownerId}, ${idempotencyKey}, ${action}, 1, 'reserved')
      on conflict (owner_id, idempotency_key) do update
        set status = 'reserved', action = excluded.action, created_at = statement_timestamp(),
          expires_at = excluded.expires_at
    `;

    const memories = acct.ai_context_consent
      ? await tx`
          select kind, fact from kaamdown_v3.memories
          where owner_id = ${ownerId}
          order by updated_at desc
          limit ${SHARED_PROVIDER_LIMITS.maxMemoriesInContext}
        `
      : [];
    const summaries = acct.ai_context_consent && acct.ai_summary_consent
      ? await tx`
          select summary from kaamdown_v3.summaries
          where owner_id = ${ownerId} and expires_at > statement_timestamp()
          order by created_at desc
          limit ${SHARED_PROVIDER_LIMITS.maxSummariesInContext}
        `
      : [];

    return {
      aiContextConsent: Boolean(acct.ai_context_consent),
      aiSummaryConsent: Boolean(acct.ai_summary_consent),
      aiFallbackConsent: Boolean(acct.ai_fallback_consent),
      groqAvailable,
      cfAvailable,
      memories: memories.map((m) => ({ kind: String(m.kind), fact: String(m.fact) })),
      summaries: summaries.map((s) => String(s.summary)),
    };
  });
}

async function settleTurn(
  ownerId: string,
  idempotencyKey: string,
  provider: ProviderId,
  fallbackUsed: boolean,
  tokensUsed: number,
  neuronsEst: number,
  planning: boolean,
  now: Date,
): Promise<void> {
  await withOwnerTx(ownerId, async (tx) => {
    await ensureAccount(tx, ownerId, now);
    await tx`
      update kaamdown_v3.request_ledger
      set status = 'settled',
          provider = ${provider},
          fallback_used = ${fallbackUsed},
          tokens_used = ${Math.max(0, tokensUsed)},
          neurons_est = ${Math.max(0, neuronsEst)}
      where owner_id = ${ownerId} and idempotency_key = ${idempotencyKey}
    `;
    if (provider === "groq" && tokensUsed > 0) {
      const { dayKey, minKey } = groqWindowKeys(now);
      const delta = tokensUsed - groqEstimate(planning);
      await tx`select window_key from kaamdown_v3.provider_windows
        where window_key in (${dayKey},${minKey}) order by window_key for update`;
      await tx`update kaamdown_v3.provider_windows set tokens = tokens + ${delta}
        where window_key in (${dayKey},${minKey})`;
    }
    await tx`
      update kaamdown_v3.accounts
      set in_flight_key = null, in_flight_until = null, updated_at = statement_timestamp()
      where owner_id = ${ownerId} and in_flight_key = ${idempotencyKey}
    `;
  });
}

async function releaseTurn(ownerId: string, idempotencyKey: string): Promise<void> {
  await withOwnerTx(ownerId, async (tx) => {
    await tx`
      update kaamdown_v3.request_ledger
      set status = 'refunded'
      where owner_id = ${ownerId} and idempotency_key = ${idempotencyKey} and status = 'reserved'
    `;
    await tx`
      update kaamdown_v3.accounts
      set in_flight_key = null, in_flight_until = null, updated_at = statement_timestamp()
      where owner_id = ${ownerId} and in_flight_key = ${idempotencyKey}
    `;
  });
}

export async function handleRequest(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });

  const path = new URL(req.url).pathname.replace(/^\/kaamdown-v3/, "");
  if (path === "/health" && req.method === "GET") {
    return json(200, {
      ok: true,
      primary_model: SHARED_PROVIDER_LIMITS.groq.model,
      secondary_model: SHARED_PROVIDER_LIMITS.cloudflare.model,
    });
  }

  try {
    const ownerId = await verifyOwner(req);
    const now = new Date();
    const killSwitch = Deno.env.get("AI_KILL_SWITCH") === "true";
    const groqConfigured = Boolean(Deno.env.get("GROQ_API_KEY")?.trim());
    const cfConfigured =
      Boolean(Deno.env.get("CLOUDFLARE_ACCOUNT_ID")?.trim()) &&
      Boolean(Deno.env.get("CLOUDFLARE_API_TOKEN")?.trim());

    // Keep /v1/usage as backward-compatible alias alongside /v1/availability (no personal credits).
    if ((path === "/v1/availability" || path === "/v1/usage") && req.method === "GET") {
      const status = await withOwnerTx(ownerId, async (tx) => {
        const acct = await ensureAccount(tx, ownerId, now);
        const groqCooling = await isProviderCoolingDown(tx, "groq", now);
        const cfCooling = await isProviderCoolingDown(tx, "cloudflare", now);
        const groqReady = !killSwitch && groqConfigured && !groqCooling &&
          await groqCapacity(tx, now, false, false);
        const cfReady = !killSwitch && cfConfigured && !cfCooling && Boolean(acct.ai_fallback_consent) &&
          await cfCapacity(tx, now, false, false);
        return {
          available: groqReady || cfReady,
          time_zone: String(acct.time_zone),
          ai_context_consent: Boolean(acct.ai_context_consent),
          ai_summary_consent: Boolean(acct.ai_summary_consent),
          ai_fallback_consent: Boolean(acct.ai_fallback_consent),
          evening_check_in: Boolean(acct.evening_check_in),
          kill_switch: killSwitch,
          groq_ready: groqReady,
          cloudflare_fallback_ready: cfReady,
        };
      });
      return json(200, status);
    }

    if (path === "/v1/consent" && req.method === "POST") {
      const body = ConsentWriteSchema.parse(await req.json());
      if (body.time_zone && !isValidTimeZone(body.time_zone)) {
        throw new HttpProblem(400, "Invalid time zone.", "invalid_tz");
      }
      const updated = await withOwnerTx(ownerId, async (tx) => {
        const acct = await ensureAccount(tx, ownerId, now);
        const nextContext = body.ai_context_consent ?? Boolean(acct.ai_context_consent);
        const nextSummary = body.ai_summary_consent ?? Boolean(acct.ai_summary_consent);
        const nextFallback = body.ai_fallback_consent ?? Boolean(acct.ai_fallback_consent);
        const nextEvening = body.evening_check_in ?? Boolean(acct.evening_check_in);
        const nextTz = body.time_zone ?? String(acct.time_zone);
        if (!nextSummary) {
          await tx`delete from kaamdown_v3.summaries where owner_id = ${ownerId}`;
        }
        const rows = await tx`
          update kaamdown_v3.accounts
          set ai_context_consent = ${nextContext},
              ai_summary_consent = ${nextSummary},
              ai_fallback_consent = ${nextFallback},
              evening_check_in = ${nextEvening},
              time_zone = ${nextTz},
              updated_at = statement_timestamp()
          where owner_id = ${ownerId}
          returning time_zone, ai_context_consent, ai_summary_consent, ai_fallback_consent, evening_check_in
        `;
        return rows[0];
      });
      return json(200, updated);
    }

    if (path === "/v1/memory") {
      if (req.method === "GET") {
        const rows = await withOwnerTx(ownerId, (tx) =>
          tx`select id, kind, fact, updated_at from kaamdown_v3.memories where owner_id = ${ownerId} order by updated_at desc`
        );
        return json(200, { memories: rows });
      }
      if (req.method === "POST") {
        const body = MemoryWriteSchema.parse(await req.json());
        const inserted = await withOwnerTx(ownerId, async (tx) => {
          await ensureAccount(tx, ownerId, now);
          const rows = await tx`
            insert into kaamdown_v3.memories (owner_id, kind, fact)
            values (${ownerId}, ${body.kind}, ${body.fact})
            returning id, kind, fact, updated_at
          `;
          return rows[0];
        });
        return json(201, inserted);
      }
      if (req.method === "DELETE") {
        const id = new URL(req.url).searchParams.get("id");
        if (!z.uuid().safeParse(id).success) throw new HttpProblem(400, "Invalid memory id.", "missing_id");
        await withOwnerTx(ownerId, (tx) =>
          tx`delete from kaamdown_v3.memories where owner_id = ${ownerId} and id = ${id}::uuid`
        );
        return json(200, { deleted: true });
      }
    }

    if (killSwitch && (path === "/v1/extract" || path === "/v1/assistant")) {
      throw new HttpProblem(503, "AI is unavailable right now.", "kill_switch");
    }

    const groqKey = Deno.env.get("GROQ_API_KEY");
    const cfAccountId = Deno.env.get("CLOUDFLARE_ACCOUNT_ID");
    const cfToken = Deno.env.get("CLOUDFLARE_API_TOKEN");

    const runCompletion = async (
      action: AiAction,
      idempotencyKey: string,
      promptInput: Parameters<typeof callGroqStructured>[0],
    ) => {
      const ticket = await reserveSharedCapacity(
        ownerId,
        idempotencyKey,
        action,
        promptInput.planning,
        now,
      );
      promptInput.intent = action;
      if (action !== "extract") {
        promptInput.allowProposals = ticket.aiContextConsent && action !== "summary";
        promptInput.memories = ticket.memories;
        promptInput.summaries = ticket.summaries;
        if (!ticket.aiContextConsent) {
          promptInput.tasks = [];
          promptInput.recentTurns = [];
        }
      }
      let dispatchTime = now;
      try {
        const { result, fallbackUsed } = await dispatchWithFallback({
          primaryAvailable: ticket.groqAvailable,
          secondaryAvailable: ticket.cfAvailable,
          secondaryConsented: ticket.aiFallbackConsent,
          callPrimary: () => callGroqStructured(promptInput, groqKey, fetch, () => {
            dispatchTime = new Date();
            return withOwnerTx(ownerId, tx => groqCapacity(tx, dispatchTime, promptInput.planning, true));
          }),
          callSecondary: async () => {
            const reserved = await withOwnerTx(ownerId, async tx => {
              const time = new Date();
              const account = await ensureAccount(tx, ownerId, time);
              if (!account.ai_fallback_consent || await isProviderCoolingDown(tx, "cloudflare", time)) return false;
              if (!account.ai_context_consent && ticket.aiContextConsent ||
                  !account.ai_summary_consent && ticket.summaries.length) return false;
              return cfCapacity(tx, time, promptInput.planning, true);
            });
            if (!reserved) throw new HttpProblem(503, "AI is unavailable right now.", "global_unavailable");
            return callCloudflareStructured(promptInput, cfAccountId, cfToken);
          },
          onProviderError: async (provider, err) => {
            if (err.code === "rate_limited" || err.code === "secondary_rate_limited") {
              await setProviderCooldown(
                ownerId,
                provider,
                provider === "groq"
                  ? SHARED_PROVIDER_LIMITS.groq.cooldownMs429
                  : SHARED_PROVIDER_LIMITS.cloudflare.cooldownMs429,
                err.code,
                new Date(),
              );
            } else if (err.fallbackEligible || err.code === "secondary_network_error" || err.code === "secondary_unavailable") {
              await setProviderCooldown(
                ownerId,
                provider,
                provider === "groq"
                  ? SHARED_PROVIDER_LIMITS.groq.cooldownMs5xx
                  : SHARED_PROVIDER_LIMITS.cloudflare.cooldownMs5xx,
                err.code,
                new Date(),
              );
            }
          },
        });
        await settleTurn(
          ownerId,
          idempotencyKey,
          result.provider,
          fallbackUsed,
          result.tokensUsed,
          result.neuronsEst,
          promptInput.planning,
          dispatchTime,
        );
        return json(200, {
          reply: result.reply,
          provider: result.provider,
          fallback_used: fallbackUsed,
          availability: {
            available: true,
            time_zone: promptInput.timeZone,
            kill_switch: false,
          },
        });
      } catch (err) {
        await releaseTurn(ownerId, idempotencyKey);
        throw err;
      }
    };

    if (path === "/v1/extract" && req.method === "POST") {
      const parsed = ExtractRequestSchema.safeParse(await req.json());
      if (!parsed.success) throw new HttpProblem(400, "Invalid extraction request.", "bad_request");
      const reqData = parsed.data;
      return await runCompletion("extract", reqData.idempotency_key, {
        userText: reqData.text,
        localDate: reqData.local_date,
        localTime: reqData.local_time,
        timeZone: reqData.time_zone,
        outputLanguage: reqData.output_language,
        spokenLocale: reqData.spoken_locale,
        planning: false,
        allowProposals: false,
      });
    }

    if (path === "/v1/assistant" && req.method === "POST") {
      const parsed = AssistantRequestSchema.safeParse(await req.json());
      if (!parsed.success) throw new HttpProblem(400, "Invalid assistant request.", "bad_request");
      const reqData = parsed.data;
      const action: AiAction = reqData.intent;
      return await runCompletion(action, reqData.idempotency_key, {
        userText: reqData.text,
        localDate: reqData.local_date,
        localTime: reqData.local_time,
        timeZone: reqData.time_zone,
        outputLanguage: reqData.output_language,
        spokenLocale: reqData.spoken_locale,
        planning: action === "plan" || action === "bulk",
        allowProposals: false,
        tasks: reqData.tasks,
        recentTurns: reqData.recent_turns,
      });
    }

    return json(404, { error: "Not found" });
  } catch (err) {
    if (err instanceof SyntaxError || err instanceof z.ZodError) {
      return json(400, { error: "Invalid request.", code: "bad_request" });
    }
    if (err instanceof postgres.PostgresError && err.code === "22023" && path === "/v1/memory") {
      return json(409, { error: "You can save up to 50 memories.", code: "memory_limit" });
    }
    if (err instanceof HttpProblem) {
      return json(err.status, { error: err.message, code: err.code });
    }
    return json(500, { error: "AI is unavailable right now.", code: "internal" });
  }
}

if (import.meta.main) {
  Deno.serve(handleRequest);
}
