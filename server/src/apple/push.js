import { appleToken } from "../bytes.js";

// Alerts, through Apple's push service.

export function applePush({ teamID, keyID, key, topic, fetch, now }) {
  let made;
  return {
    isReady: Boolean(teamID && keyID && key),
    /** @returns "sent", "gone" (this address is dead) or "failed" (try again) */
    async send({ token, env, payload, collapse, expires }) {
      if (!this.isReady) return "failed";
      // Apple wants the same token used for 20 to 60 minutes.
      if (!made || now() - made.at > 40 * 60_000) made = { at: now(), token: await appleToken({ teamID, keyID, key }, now()) };
      const host = env === "development" ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com";
      const response = await fetch(new Request(`${host}/3/device/${token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${made.token}`, "apns-topic": topic, "apns-push-type": "alert", "apns-priority": "10",
          "apns-collapse-id": collapse, "apns-expiration": String(Math.floor(expires / 1000)), "content-type": "application/json",
        },
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(6_000),
      }));
      if (response.ok) return "sent";
      if (response.status === 410) return "gone";
      const reason = (await response.json().catch(() => ({}))).reason;
      if (reason === "BadDeviceToken" || reason === "Unregistered" || reason === "DeviceTokenNotForTopic") return "gone";
      if (reason === "ExpiredProviderToken") made = undefined;
      return "failed";
    },
  };
}
