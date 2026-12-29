// Encodings and the two kinds of signature used here, on Web Crypto so the
// same code runs in Node and in a Worker.

const encoder = new TextEncoder();
export const utf8 = (text) => encoder.encode(text);

export function base64url(bytes) {
  let text = "";
  for (const byte of new Uint8Array(bytes)) text += String.fromCharCode(byte);
  return btoa(text).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

export function fromBase64(text) {
  const plain = atob(text.replaceAll("-", "+").replaceAll("_", "/").replace(/\s/g, ""));
  return Uint8Array.from(plain, (c) => c.charCodeAt(0));
}

export const hex = (bytes) => Array.from(new Uint8Array(bytes), (b) => b.toString(16).padStart(2, "0")).join("");
export const sha256 = async (bytes) => hex(await crypto.subtle.digest("SHA-256", bytes));

export async function hmac(secret, bytes) {
  const key = await crypto.subtle.importKey("raw", utf8(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return hex(await crypto.subtle.sign("HMAC", key, bytes));
}

/** Compares without giving away how much of it was right. */
export function same(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return difference === 0;
}

export const randomID = () => hex(crypto.getRandomValues(new Uint8Array(16)));

/** A short-lived ES256 token signed with an Apple .p8 key. */
export async function appleToken({ teamID, keyID, key }, now) {
  const der = fromBase64(key.replace(/-----[^-]+-----/g, ""));
  const signer = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const part = (value) => base64url(utf8(JSON.stringify(value)));
  const unsigned = `${part({ alg: "ES256", kid: keyID })}.${part({ iss: teamID, iat: Math.floor(now / 1000) })}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, signer, utf8(unsigned));
  return `${unsigned}.${base64url(signature)}`;
}
