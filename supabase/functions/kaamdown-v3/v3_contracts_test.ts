import { callCloudflareStructured } from "./cloudflare.ts";
import {
  HttpProblem,
  nextLocalMidnightUtc,
  SYSTEM_INSTRUCTIONS,
  validateReplyAgainstContext,
} from "./contracts.ts";
import { callGroqStructured } from "./groq.ts";
import { dispatchWithFallback } from "./providers.ts";

function assert(cond: unknown, msg: string): asserts cond {
  if (!cond) throw new Error(`ASSERT FAILED: ${msg}`);
}

const sampleReplyJson = JSON.stringify({
  message: "Draft ready.",
  tasks: [
    {
      draft_id: "d1",
      title: "Call Rahul",
      notes: null,
      date_expression: "tomorrow",
      time: null,
      reminder_type: "notification",
      clarifications: [
        {
          field: "time",
          question: "8 AM or 8 PM?",
          input_type: "single_choice",
          options: ["08:00", "20:00"],
        },
      ],
    },
  ],
  proposals: [],
  memory_suggestions: [],
});

Deno.test("validateReplyAgainstContext accepts valid extraction & rejects invented refs", () => {
  const valid = validateReplyAgainstContext(JSON.parse(sampleReplyJson), new Set(), false);
  assert(valid.tasks.length === 1, "expected 1 task");

  let rejected = false;
  try {
    validateReplyAgainstContext(
      {
        message: "Rescheduled.",
        tasks: [],
        proposals: [
          {
            task_ref: "t9",
            change: {
              action: "reschedule",
              title: null,
              date_expression: "Friday",
              time: null,
              reminder_type: null,
            },
          },
        ],
        memory_suggestions: [],
      },
      new Set(["t1"]),
      true,
    );
  } catch (e) {
    rejected = e instanceof HttpProblem && e.code === "invented_ref";
  }
  assert(rejected, "invented task ref must be rejected");
});

Deno.test("validateReplyAgainstContext converts timed task without date into a date clarification", () => {
  const res = validateReplyAgainstContext(
    {
      message: "Draft",
      tasks: [
        {
          draft_id: "d1",
          title: "Call Mom",
          notes: null,
          date_expression: null,
          time: "08:00",
          reminder_type: null,
          clarifications: [],
        },
      ],
      proposals: [],
      memory_suggestions: [],
    },
    new Set(),
    false,
  );
  assert(res.tasks[0].clarifications.length === 1, "expected auto date clarification");
  assert(res.tasks[0].clarifications[0].field === "date", "expected date field");
});

Deno.test("callGroqStructured uses openai/gpt-oss-20b, low reasoning for extract, and marks 429 fallbackEligible", async () => {
  let sentBody: Record<string, unknown> = {};
  const okSend: typeof fetch = (_input, init) => {
    sentBody = JSON.parse(String(init?.body ?? "{}"));
    return Promise.resolve(
      new Response(
        JSON.stringify({
          choices: [{ message: { content: sampleReplyJson } }],
          usage: { total_tokens: 390 },
        }),
        { status: 200 },
      ),
    );
  };

  const res = await callGroqStructured(
    {
      userText: "Call Rahul tomorrow at 7 actually 8",
      localDate: "2026-12-29",
      localTime: "12:00",
      timeZone: "Asia/Kolkata",
      outputLanguage: "English",
      spokenLocale: "en-IN",
      planning: false,
      allowProposals: false,
    },
    "gsk_test_fake",
    okSend,
  );
  assert(sentBody.model === "openai/gpt-oss-20b", "wrong model");
  assert(sentBody.reasoning_effort === "low", "expected low reasoning effort");
  assert(res.provider === "groq" && res.tokensUsed === 390, "unexpected result");

  const rateSend: typeof fetch = () => Promise.resolve(new Response("{}", { status: 429 }));
  let got429 = false;
  try {
    await callGroqStructured(
      {
        userText: "Test",
        localDate: "2026-12-29",
        localTime: "12:00",
        timeZone: "Asia/Kolkata",
        outputLanguage: "English",
        spokenLocale: "en-IN",
        planning: false,
        allowProposals: false,
      },
      "gsk_test_fake",
      rateSend,
    );
  } catch (e) {
    got429 = e instanceof HttpProblem &&
      e.status === 429 &&
      e.code === "rate_limited" &&
      e.fallbackEligible === true;
  }
  assert(got429, "429 must be fallbackEligible");
});

Deno.test("callCloudflareStructured validates @cf/openai/gpt-oss-20b identically including fenced JSON", async () => {
  let calledUrl = "";
  const send: typeof fetch = (input) => {
    calledUrl = String(input);
    return Promise.resolve(
      new Response(
        JSON.stringify({
          choices: [{ message: { content: "```json\n" + sampleReplyJson + "\n```" } }],
          usage: { total_tokens: 300 },
        }),
        { status: 200 },
      ),
    );
  };
  const res = await callCloudflareStructured(
    {
      userText: "Call Rahul",
      localDate: "2026-12-29",
      localTime: "12:00",
      timeZone: "Asia/Kolkata",
      outputLanguage: "English",
      spokenLocale: "en-IN",
      planning: false,
      allowProposals: false,
    },
    "acct_test",
    "tok_test",
    send,
  );
  assert(calledUrl.includes("acct_test/ai/v1/chat/completions"), "unexpected CF URL");
  assert(res.provider === "cloudflare" && res.neuronsEst === 250, "unexpected CF result");
});

Deno.test("dispatchWithFallback enforces secondary consent and blocks fallback on validation error", async () => {
  let cfCalls = 0;
  const fakeCf = () => {
    cfCalls++;
    return Promise.resolve({
      provider: "cloudflare" as const,
      reply: JSON.parse(sampleReplyJson),
      tokensUsed: 100,
      neuronsEst: 250,
    });
  };

  // 1. Allowed fallback on eligible 429 when consented.
  const ok = await dispatchWithFallback({
    primaryAvailable: true,
    secondaryAvailable: true,
    secondaryConsented: true,
    callPrimary: () => Promise.reject(new HttpProblem(429, "busy", "rate_limited", true)),
    callSecondary: fakeCf,
  });
  assert(ok.fallbackUsed === true && ok.result.provider === "cloudflare", "expected CF fallback");
  assert(cfCalls === 1, "expected 1 CF call");

  // 2. Blocked when secondaryConsented == false.
  let blockedNoConsent = false;
  try {
    await dispatchWithFallback({
      primaryAvailable: true,
      secondaryAvailable: true,
      secondaryConsented: false,
      callPrimary: () => Promise.reject(new HttpProblem(429, "busy", "rate_limited", true)),
      callSecondary: fakeCf,
    });
  } catch (e) {
    blockedNoConsent = e instanceof HttpProblem && e.status === 429;
  }
  assert(blockedNoConsent && cfCalls === 1, "must not call CF without consent");

  // 3. Blocked on non-eligible validation error even when consented.
  let blockedValidation = false;
  try {
    await dispatchWithFallback({
      primaryAvailable: true,
      secondaryAvailable: true,
      secondaryConsented: true,
      callPrimary: () =>
        Promise.reject(new HttpProblem(502, "bad json", "invalid_model_output", false)),
      callSecondary: fakeCf,
    });
  } catch (e) {
    blockedValidation = e instanceof HttpProblem && e.status === 502;
  }
  assert(blockedValidation && cfCalls === 1, "must not fall back on validation error");
});

Deno.test("callGroqStructured retries once in json_object mode on 400 json_validate_failed", async () => {
  const formats: string[] = [];
  let attempt = 0;
  const retrySend: typeof fetch = (_input, init) => {
    attempt++;
    const body = JSON.parse(String(init?.body ?? "{}"));
    formats.push(String(body.response_format?.type ?? ""));
    if (attempt === 1) {
      return Promise.resolve(
        new Response(
          JSON.stringify({ error: { code: "json_validate_failed" } }),
          { status: 400 },
        ),
      );
    }
    return Promise.resolve(
      new Response(
        JSON.stringify({
          choices: [{ message: { content: "```json\n" + sampleReplyJson + "\n```" } }],
          usage: { total_tokens: 410 },
        }),
        { status: 200 },
      ),
    );
  };

  const res = await callGroqStructured(
    {
      userText: "Call Rahul tomorrow at 8",
      localDate: "2026-12-29",
      localTime: "16:51",
      timeZone: "Asia/Kolkata",
      outputLanguage: "English",
      spokenLocale: "en-IN",
      planning: false,
      allowProposals: false,
    },
    "gsk_test_fake",
    retrySend,
  );
  assert(formats.length === 2, `expected 2 attempts, got ${formats.length}`);
  assert(
    formats[0] === "json_schema" && formats[1] === "json_object",
    "expected strict -> json_object retry",
  );
  assert(res.tokensUsed === 410 && res.reply.tasks.length === 1, "expected validated reply");

  // Non-JSON 400 must NOT retry.
  let rejectedCalls = 0;
  const authBadSend: typeof fetch = () => {
    rejectedCalls++;
    return Promise.resolve(
      new Response(JSON.stringify({ error: { code: "invalid_api_key" } }), { status: 400 }),
    );
  };
  let threwRejected = false;
  try {
    await callGroqStructured(
      {
        userText: "Test",
        localDate: "2026-12-29",
        localTime: "16:51",
        timeZone: "Asia/Kolkata",
        outputLanguage: "English",
        spokenLocale: "en-IN",
        planning: false,
        allowProposals: false,
      },
      "gsk_test_fake",
      authBadSend,
    );
  } catch (e) {
    threwRejected = e instanceof HttpProblem && e.code === "provider_rejected" &&
      e.fallbackEligible === false;
  }
  assert(threwRejected && rejectedCalls === 1, "non-JSON 400 must fail fast without retrying");

  assert(SYSTEM_INSTRUCTIONS.includes("You are Pico"), "prompt must name Pico");
  assert(
    SYSTEM_INSTRUCTIONS.includes("never stop at an intro sentence ending in a colon"),
    "prompt must prevent bare colons",
  );
});

Deno.test("nextLocalMidnightUtc computes Asia/Kolkata midnight accurately", () => {
  const next = nextLocalMidnightUtc(new Date("2026-12-29T12:00:00Z"), "Asia/Kolkata");
  assert(next.toISOString() === "2026-12-29T18:30:00.000Z", `got ${next.toISOString()}`);
});

Deno.test("Local midnight follows both North American DST transitions", () => {
  for (
    const [instant, expected] of [
      ["2026-03-08T05:30:00Z", "2026-03-09T04:00:00.000Z"],
      ["2026-11-01T04:30:00Z", "2026-11-02T05:00:00.000Z"],
    ]
  ) {
    assert(
      nextLocalMidnightUtc(new Date(instant), "America/New_York").toISOString() === expected,
      "Changing offsets must not shift the reset hour",
    );
  }
});

Deno.test("Rejects invalid times, repeated IDs and unsupported proposal actions", () => {
  const task = { draft_id: "d", title: "Read" };
  for (
    const invalid of [
      { tasks: [{ ...task, time: "25:10" }] },
      { tasks: [{ ...task, time: "09:67" }] },
      { tasks: [{ ...task, title: "  " }] },
      { tasks: [task, task] },
      { tasks: Array.from({ length: 21 }, (_, i) => ({ ...task, draft_id: "d" + i })) },
      { proposals: [{ task_ref: "t1", change: { action: "delete" } }] },
      { proposals: [1, 2].map(() => ({ task_ref: "t1", change: { action: "complete" } })) },
      { memory_suggestions: [{ kind: "secret", fact: "fixture" }] },
    ]
  ) {
    let rejected = false;
    try {
      validateReplyAgainstContext({ message: "Test", ...invalid }, new Set(["t1"]), true);
    } catch (e) {
      rejected = e instanceof HttpProblem && e.status === 502;
    }
    assert(rejected, "invalid model response escaped review");
  }
});

Deno.test("Unexpected adapter exceptions never forward content to another processor", async () => {
  let called = false;
  try {
    await dispatchWithFallback({
      primaryAvailable: true,
      secondaryAvailable: true,
      secondaryConsented: true,
      callPrimary: () => Promise.reject(Error("fixture")),
      callSecondary: () => {
        called = true;
        return Promise.reject(Error("fixture"));
      },
    });
    throw Error("expected a failure");
  } catch (e) {
    assert(e instanceof HttpProblem && !called, "unexpected fallback");
  }
});

Deno.test("Nontransient HTTP, timeout, network and malformed provider replies", async () => {
  const input = {
    userText: "Test",
    localDate: "2026-12-29",
    localTime: "09:00",
    timeZone: "Asia/Kolkata",
    outputLanguage: "English",
    spokenLocale: "en-IN",
    planning: false,
    allowProposals: false,
  };
  for (const status of [0, 401, 403, 408, 429, 500, 503, 200]) {
    const send: typeof fetch = () =>
      status === 0
        ? Promise.reject(new TypeError("fixture"))
        : Promise.resolve(new Response("invalid", { status }));
    for (const provider of ["groq", "cloudflare"]) {
      try {
        if (provider === "groq") await callGroqStructured(input, "test", send);
        else await callCloudflareStructured(input, "test", "test", send);
        throw Error("unexpected success");
      } catch (err) {
        assert(err instanceof HttpProblem, "unsanitized provider error");
        const eligible = provider === "groq" && [0, 408, 429, 500, 503].includes(status);
        assert(err.fallbackEligible === eligible, "fallback classification");
      }
    }
  }
});
