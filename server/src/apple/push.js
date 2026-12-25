// Alerts, through Apple's push service.

const DEAD = new Set(["BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"]);

export function applePush({ token, topic, fetch }) {
  async function post(address, env, headers, payload) {
    const host = env === "development" ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com";
    const response = await fetch(new Request(`${host}/3/device/${address}`, {
      method: "POST",
      headers: { authorization: `bearer ${await token.get()}`, "apns-topic": topic, "apns-push-type": "alert", "apns-priority": "10",
        "content-type": "application/json", ...headers },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(6_000),
    }));
    const reason = response.ok ? null : (await response.json().catch(() => ({}))).reason;
    if (reason === "ExpiredProviderToken" || reason === "InvalidProviderToken") await token.drop();
    return { status: response.status, reason };
  }

  return {
    isReady: token.isReady,
    /** @returns "sent", "gone" (this address is dead) or "failed" (try again) */
    async send({ token: address, env, payload, collapse, expires }) {
      if (!token.isReady) return "failed";
      const { status, reason } = await post(address, env, { "apns-collapse-id": collapse, "apns-expiration": String(Math.floor(expires / 1000)) }, payload);
      if (status === 200) return "sent";
      return status === 410 || DEAD.has(reason) ? "gone" : "failed";
    },
    /** For the check after deploying: an address that belongs to nobody. */
    async check(env) {
      if (!token.isReady) return "not set";
      try {
        const { status, reason } = await post("0".repeat(64), env, {}, { aps: {} });
        if (reason === "BadDeviceToken") return "ok";
        return status === 403 ? `key refused: ${reason}` : `answered ${status}: ${reason}`;
      } catch { return "unreachable"; }
    },
  };
}
