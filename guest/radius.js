import { setTimeout as sleep } from "node:timers/promises";

// Pi already retries chat streams. Retry only the classifier decision here,
// before a chat model is dispatched or an MCP search is executed.
const backoff = [1000, 2000, 4000, 8000];

function transient(error, status) {
  const text = [error?.errorMessage, error?.message, error?.code, error?.cause?.code].join(" ");
  const code = Number(status ?? error?.status ?? error?.statusCode ?? text.match(/\b([45]\d\d)\b/)?.[1]);
  if (code >= 400 && code < 500 && code !== 408) return false;
  if (/\b(?:quota|credits?|unauthorized|forbidden|payment required|rate limit|invalid api key)\b/i.test(text)) return false;
  return [408, 500, 502, 503, 504].includes(code) ||
    /\b(?:EAI_AGAIN|ENOTFOUND|ETIMEDOUT|ECONNRESET|EPIPE|UND_ERR_(?:SOCKET|CONNECT_TIMEOUT)|no such host|fetch failed|bad gateway|timed out|network error|connection reset|temporarily unavailable)\b/i.test(text);
}

export async function classifyJev(pi, catalog, jev, input, signal, wait = sleep) {
  const budget = AbortSignal.timeout(45000);
  const overall = signal ? AbortSignal.any([signal, budget]) : budget;
  for (let attempt = 0; ; attempt++) {
    overall.throwIfAborted();
    const timeout = AbortSignal.timeout(15000);
    let result, status, failure;
    try {
      result = await catalog.classify(jev, input, {
        signal: AbortSignal.any([overall, timeout]),
        // One budget per decision. Do not multiply the provider's own retries.
        maxRetries: 0,
        onResponse: response => { status = response.status; },
      });
    } catch (error) {
      failure = error;
    }
    if (result?.usage) pi.appendUsage({ kind: "routing", provider: "radius", model: "jev", usage: result.usage });
    signal?.throwIfAborted();
    if (result?.stopReason === "stop") return result;
    if (!timeout.aborted && !budget.aborted && (result?.stopReason === "aborted" || failure?.name === "AbortError")) {
      throw new DOMException("Jev request aborted", "AbortError");
    }
    if (!timeout.aborted && !budget.aborted && !transient(failure ?? result, status)) {
      const code = status ?? failure?.status;
      const detail = Number.isInteger(code) ? " (HTTP " + code + ")" : "";
      throw Error("Radius Jev decision failed" + detail + ". Check access, credits and model configuration.");
    }
    if (budget.aborted || attempt >= backoff.length) {
      throw Error("Radius Jev remained unreachable after " + (attempt + 1) +
        " attempts. Check sandbox DNS and proxy connectivity, then retry.");
    }
    const delay = Math.round(backoff[attempt] * (1 + Math.random() * 0.25));
    pi.appendEntry?.("piw-jev-retry", { attempt: attempt + 1, delayMs: delay });
    await wait(delay, undefined, { signal: overall });
  }
}
