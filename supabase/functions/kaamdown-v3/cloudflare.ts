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
 * Secondary Cloudflare Workers AI Free adapter (`@cf/openai/gpt-oss-20b`).
 * Uses OpenAI-compatible Responses/Chat endpoint with strict JSON Schema validation on return.
 * Reads CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN strictly from Edge Function secrets.
 * Never logs prompts, replies, or account identifiers.
 */
export async function callCloudflareStructured(
  input: ProviderPromptInput,
  accountId: string | undefined,
  apiToken: string | undefined,
  send: typeof fetch = fetch,
): Promise<ProviderCallResult> {
  if (!accountId || accountId.trim().length === 0 || !apiToken || apiToken.trim().length === 0) {
    throw new HttpProblem(503, "Secondary AI is not configured.", "secondary_unconfigured", false);
  }

  const messages = buildProviderMessages(input);
  const url =
    `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accountId.trim())}/ai/v1/chat/completions`;

  let response: Response;
  try {
    response = await send(url, {
      method: "POST",
      redirect: "error",
      signal: AbortSignal.timeout(20_000),
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${apiToken}`,
      },
      body: JSON.stringify({
        model: SHARED_PROVIDER_LIMITS.cloudflare.model,
        messages,
        temperature: 0.1,
        max_tokens: input.planning
          ? SHARED_PROVIDER_LIMITS.planningOutputTokens
          : SHARED_PROVIDER_LIMITS.normalOutputTokens,
        response_format: {
          type: "json_schema",
          json_schema: {
            name: "kaamdown_v3_reply",
            strict: true,
            schema: STRUCTURED_RESPONSE_JSON_SCHEMA,
          },
        },
      }),
    });
  } catch {
    throw new HttpProblem(503, "AI is unavailable right now.", "secondary_network_error", false);
  }

  if (response.status === 429) {
    throw new HttpProblem(429, "AI is temporarily busy.", "secondary_rate_limited", false);
  }
  if (!response.ok) {
    throw new HttpProblem(503, "AI is unavailable right now.", "secondary_unavailable", false);
  }

  let data: {
    choices?: Array<{ message?: { content?: string | object } }>;
    usage?: { total_tokens?: number };
    result?: { response?: string | object };
  };
  try {
    data = await response.json();
  } catch {
    throw new HttpProblem(502, "Could not parse secondary AI response.", "invalid_model_output", false);
  }

  const rawContent = data.choices?.[0]?.message?.content ?? data.result?.response;
  let parsedJson: unknown;
  if (typeof rawContent === "object" && rawContent !== null) {
    parsedJson = rawContent;
  } else if (typeof rawContent === "string" && rawContent.trim().length > 0) {
    // Strip optional markdown code fences if Workers AI wraps JSON.
    const cleaned = rawContent
      .trim()
      .replace(/^```(?:json)?\s*/i, "")
      .replace(/\s*```$/, "");
    try {
      parsedJson = JSON.parse(cleaned);
    } catch {
      throw new HttpProblem(502, "Secondary AI reply was not valid JSON.", "invalid_json", false);
    }
  } else {
    throw new HttpProblem(502, "Secondary AI returned an empty reply.", "empty_model_output", false);
  }

  // Enforce the exact same schema and semantic validation as Groq.
  const reply = reviewProviderReply(parsedJson, input);
  const tokensUsed = Math.max(0, Math.round(data.usage?.total_tokens ?? 0));
  const neuronsEst = input.planning
    ? SHARED_PROVIDER_LIMITS.cloudflare.estNeuronsPlanning
    : SHARED_PROVIDER_LIMITS.cloudflare.estNeuronsNormal;
  return {
    provider: "cloudflare",
    reply,
    tokensUsed,
    neuronsEst,
  };
}
