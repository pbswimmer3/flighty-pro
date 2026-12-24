import { randomID } from "../bytes.js";

// Apple keeps two bits for each iPhone and gives them only to this developer's
// server. They stay when the app is deleted, which is the point: the count of
// free flights has to outlive a reinstall, and an App Attest key does not.
//
// The two bits are one number, 0 to 3: how many free flights this iPhone took.

export class DeviceCheckError extends Error {}

export function deviceCheck({ token, fetch, now, development = false }) {
  const host = development ? "https://api.development.devicecheck.apple.com" : "https://api.devicecheck.apple.com";

  async function ask(path, body) {
    const signed = await token.get();
    try {
      return await fetch(new Request(`${host}/v1/${path}`, {
        method: "POST",
        headers: { authorization: `Bearer ${signed}`, "content-type": "application/json" },
        body: JSON.stringify({ transaction_id: randomID(), timestamp: now(), ...body }),
        signal: AbortSignal.timeout(6_000),
      }));
    } catch { throw new DeviceCheckError("unreachable"); }
  }

  async function call(path, body) {
    if (!token.isReady) throw new DeviceCheckError("not set up");
    const response = await ask(path, body);
    if (response.ok) return response.text();
    if (response.status === 401) await token.drop();
    // 400 is a token Apple doesn't know: not a real iPhone with this app.
    throw new DeviceCheckError(response.status === 400 ? "not_a_device" : "failed");
  }

  return {
    isReady: token.isReady,
    async used(device) {
      const text = await call("query_two_bits", { device_token: device });
      // An iPhone nothing was ever saved for gets a sentence instead of JSON.
      let bits = {};
      try { bits = JSON.parse(text); } catch {}
      return (bits.bit0 ? 1 : 0) + (bits.bit1 ? 2 : 0);
    },
    async setUsed(device, count) {
      await call("update_two_bits", { device_token: device, bit0: (count & 1) === 1, bit1: (count & 2) === 2 });
    },
    /** For the check after deploying: does Apple take our key? Asks about no iPhone. */
    async check() {
      if (!token.isReady) return "not set";
      const status = await ask("validate_device_token", { device_token: "check" }).then((r) => r.status, () => 0);
      return status === 400 ? "ok" : status === 401 ? "key refused" : status ? `answered ${status}` : "unreachable";
    },
  };
}
