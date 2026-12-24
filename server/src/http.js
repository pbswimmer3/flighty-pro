// Answers and refusals. A refusal carries a code the app turns into its own
// words, never text from somewhere else.

export class Refusal extends Error {
  constructor(status, code, extra = {}) {
    super(code);
    this.status = status;
    this.code = code;
    this.extra = extra;
  }
}

export function json(status, body, headers = {}) {
  return new Response(body === null ? null : JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", ...headers },
  });
}

export function refusal(error) {
  const headers = error.extra.retryAfter ? { "retry-after": String(error.extra.retryAfter) } : {};
  return json(error.status, { error: { code: error.code, ...error.extra } }, headers);
}

/** The request's JSON object, or a refusal. Nothing the app sends is large. */
export async function readJSON(request, limit = 32_768) {
  const text = await request.text();
  if (text.length > limit) throw new Refusal(413, "too_large");
  try {
    const body = text ? JSON.parse(text) : {};
    if (body && typeof body === "object" && !Array.isArray(body)) return body;
  } catch {}
  throw new Refusal(400, "bad_request");
}
