import { appleToken, randomID } from "../bytes.js";

// Apple keeps two bits for each iPhone and gives them only to this developer's
// server. They stay when the app is deleted, which is the point: the count of
// free flights has to outlive a reinstall, and an App Attest key does not.
//
// The two bits are one number, 0 to 3: how many free flights this iPhone took.

export class DeviceCheckError extends Error {}

export function deviceCheck({ teamID, keyID, key, fetch, now, development = false }) {
  const host = development ? "https://api.development.devicecheck.apple.com" : "https://api.devicecheck.apple.com";
  let made;

  async function call(path, body) {
    if (!made || now() - made.at > 30 * 60_000) made = { at: now(), token: await appleToken({ teamID, keyID, key }, now()) };
    let response;
    try {
      response = await fetch(new Request(`${host}/v1/${path}`, {
        method: "POST",
        headers: { authorization: `Bearer ${made.token}`, "content-type": "application/json" },
        body: JSON.stringify({ transaction_id: randomID(), timestamp: now(), ...body }),
        signal: AbortSignal.timeout(6_000),
      }));
    } catch { throw new DeviceCheckError("unreachable"); }
    if (response.ok) return response.text();
    // 400 is a token Apple doesn't know: not a real iPhone with this app.
    throw new DeviceCheckError(response.status === 400 ? "not_a_device" : "failed");
  }

  return {
    isReady: Boolean(teamID && keyID && key),
    async used(token) {
      const text = await call("query_two_bits", { device_token: token });
      // An iPhone nothing was ever saved for gets a sentence instead of JSON.
      let bits = {};
      try { bits = JSON.parse(text); } catch {}
      return (bits.bit0 ? 1 : 0) + (bits.bit1 ? 2 : 0);
    },
    async setUsed(token, count) {
      await call("update_two_bits", { device_token: token, bit0: (count & 1) === 1, bit1: (count & 2) === 2 });
    },
  };
}
