import {
  HttpProblem,
  SHARED_PROVIDER_LIMITS,
  STRUCTURED_RESPONSE_JSON_SCHEMA,
} from "./contracts.ts";
import { reviewProviderReply } from "./review.ts";
import {
  ProviderCallResult,
  ProviderPromptInput,
  buildProviderMessages,
} from "./providers.ts";

/**
 * Primary Groq Free adapter (`openai/gpt-oss-20b`, strict JSON Schema, low reasoning effort).
 * Never uploads audio, never logs prompts or replies, never switches to paid tiers.
 */
export async function callGroqStructured(
  input: ProviderPromptInput,
  apiKey: string | undefined,
  send: typeof fetch = fetch,
  reserveRetry?: () => Promise<boolean>,
): Promise<ProviderCallResult> {
  if (!apiKey || apiKey.trim().length === 0) {
    throw new HttpProblem(503, "AI is unavailable right now.", "unconfigured", true);
  }

  const messages = buildProviderMessages(input);

  const postGroq = (useStrictSchema: boolean) =>
    send("https://api.groq.com/openai/v1/chat/completions", {
      method: "POST",
      redirect: "error",
      signal: AbortSignal.timeout(18_000),
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model: SHARED_PROVIDER_LIMITS.groq.model,
        messages,
        temperature: 0.1,
        reasoning_effort: input.planning ? "medium" : "low",
        max_completion_tokens: input.planning
          ? SHARED_PROVIDER_LIMITS.planningOutputTokens
          : SHARED_PROVIDER_LIMITS.normalOutputTokens,
        response_format: useStrictSchema
          ? {
              type: "json_schema",
              json_schema: {
                name: "kaamdown_v3_reply",
                strict: true,
                schema: STRUCTURED_RESPONSE_JSON_SCHEMA,
              },
            }
          : { type: "json_object" },
      }),
    });

  let response: Response;
  try {
    response = await postGroq(true);
  } catch {
    throw new HttpProblem(503, "AI is unavailable right now.", "network_error", true);
  }

  // `openai/gpt-oss-20b` intermittently throws 400 `json_validate_failed` under strict decoding.
  // Retry once in `json_object` mode and enforce our identical Zod validator on return.
  if (response.status === 400) {
    let groqCode = "bad_request";
    try {
      const errBody = await response.json();
      const rawCode = errBody?.error?.code;
      if (typeof rawCode === "string" && rawCode.length <= 64) {
        groqCode = rawCode;
      }
    } catch {
      // Never leak raw error body.
    }
    if (groqCode === "json_validate_failed") {
      if (reserveRetry && !(await reserveRetry())) {
        throw new HttpProblem(503, "AI is unavailable right now.", "primary_unavailable", true);
      }
      try {
        response = await postGroq(false);
      } catch {
        throw new HttpProblem(503, "AI is unavailable right now.", "network_error", true);
      }
    } else {
      throw new HttpProblem(503, "AI is unavailable right now.", "provider_rejected", false);
    }
  }

  if (response.status === 429) {
    console.warn(JSON.stringify({ event: "groq_error", status: 429, code: "rate_limited" }));
    throw new HttpProblem(429, "AI is temporarily busy.", "rate_limited", true);
  }
  if (response.status >= 500 || response.status === 408) {
    console.warn(JSON.stringify({ event: "groq_error", status: response.status, code: "provider_unavailable" }));
    throw new HttpProblem(503, "AI is unavailable right now.", "provider_unavailable", true);
  }
  if (!response.ok) {
    await response.body?.cancel();
    // Non-transient 4xx (bad auth/schema) must NOT trigger fallback blind retries.
    throw new HttpProblem(503, "AI is unavailable right now.", "provider_rejected", false);
  }

  let data: {
    choices?: Array<{ message?: { content?: string } }>;
    usage?: { total_tokens?: number };
  };
  try {
    data = await response.json();
  } catch {
    throw new HttpProblem(502, "Could not parse AI response.", "invalid_model_output", false);
  }

  const content = data.choices?.[0]?.message?.content;
  if (typeof content !== "string" || content.trim().length === 0) {
    throw new HttpProblem(502, "AI returned an empty reply.", "empty_model_output", false);
  }

  const cleaned = content
    .trim()
    .replace(/^```(?:json)?\s*/i, "")
    .replace(/\s*```$/, "");

  let parsedJson: unknown;
  try {
    parsedJson = JSON.parse(cleaned);
  } catch {
    throw new HttpProblem(502, "AI reply was not valid JSON.", "invalid_json", false);
  }

  const reply = reviewProviderReply(parsedJson, input);
  const tokensUsed = Math.max(0, Math.round(data.usage?.total_tokens ?? 0));
  return {
    provider: "groq",
    reply,
    tokensUsed,
    neuronsEst: 0,
  };
}
