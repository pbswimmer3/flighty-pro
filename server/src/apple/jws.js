import { fromBase64, sha256, utf8 } from "../bytes.js";

// Checks a message signed by the App Store: a purchase (from the app) or a
// refund (from Apple's server notifications). The certificates that come with
// it must lead to Apple's root, and be the kind Apple uses for this.
//
// SHA-256 of "Apple Root CA - G3", as macOS lists it.
export const APPLE_ROOT = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";

const OID = {
  leaf: "06 0a 2a 86 48 86 f7 63 64 06 0b 01",          // 1.2.840.113635.100.6.11.1
  intermediate: "06 0a 2a 86 48 86 f7 63 64 06 02 01",  // 1.2.840.113635.100.6.2.1
  p256: "06 08 2a 86 48 ce 3d 03 01 07",
  p384: "06 05 2b 81 04 00 22",
  sha256: "06 08 2a 86 48 ce 3d 04 03 02",
  sha384: "06 08 2a 86 48 ce 3d 04 03 03",
};
const bytesOf = (text) => text.split(" ").map((b) => parseInt(b, 16));
const has = (bytes, oid) => {
  const wanted = bytesOf(oid);
  return bytes.some((_, i) => wanted.every((b, j) => bytes[i + j] === b));
};
const equal = (a, b) => a.length === b.length && a.every((byte, i) => byte === b[i]);

/** Reads the message without checking it. Only for deciding how to check. */
export function peek(jws) {
  const [header, payload] = String(jws).split(".").slice(0, 2).map((part) => JSON.parse(new TextDecoder().decode(fromBase64(part))));
  return { header, payload };
}

/** The payload, or a thrown error. */
export async function verifyAppleJWS(jws, { root = APPLE_ROOT, anyChain = false } = {}) {
  const { header, payload } = peek(jws);
  if (header.alg !== "ES256" || !Array.isArray(header.x5c) || header.x5c.length < 1) throw new Error("not signed by Apple");
  const chain = header.x5c.map((text) => certificate(fromBase64(text)));

  // `anyChain` is for purchases made in Xcode, which signs with a certificate
  // of its own. Only the local server allows those.
  if (!anyChain) {
    if (chain.length !== 3) throw new Error("wrong chain");
    const [leaf, intermediate, anchor] = chain;
    if ((await sha256(anchor.der)) !== root) throw new Error("wrong root");
    if (!has(leaf.der, OID.leaf) || !has(intermediate.der, OID.intermediate)) throw new Error("wrong kind of certificate");
    const at = Number(payload.signedDate) || Date.now();
    for (const [child, parent] of [[leaf, intermediate], [intermediate, anchor]]) {
      if (at < child.from || at > child.until) throw new Error("certificate out of date");
      if (!equal(child.issuer, parent.subject) || !(await isSigned(child, parent))) throw new Error("broken chain");
    }
  }

  const [head, body, signature] = jws.split(".");
  const key = await publicKey(chain[0]);
  if (!(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, fromBase64(signature), utf8(`${head}.${body}`)))) throw new Error("bad signature");
  return payload;
}

// MARK: Just enough X.509

function node(bytes, at) {
  let length = bytes[at + 1], start = at + 2;
  if (length & 0x80) {
    const size = length & 0x7f;
    length = 0;
    for (let i = 0; i < size; i++) length = length * 256 + bytes[start++];
  }
  if (!(start + length <= bytes.length)) throw new Error("unreadable certificate");
  return { tag: bytes[at], at, start, end: start + length };
}

function children(bytes, parent) {
  const list = [];
  for (let at = parent.start; at < parent.end; at = list.at(-1).end) list.push(node(bytes, at));
  return list;
}

function certificate(der) {
  const [tbs, algorithm, signature] = children(der, node(der, 0));
  const whole = (part) => der.subarray(part.at, part.end);
  const parts = children(der, tbs);
  const first = parts[0].tag === 0xa0 ? 1 : 0;   // the version is optional
  const [, , issuer, validity, subject, key] = parts.slice(first);
  const [from, until] = children(der, validity).map((part) => date(der.subarray(part.start, part.end), part.tag));
  return {
    der, tbs: whole(tbs), algorithm: whole(algorithm), signature: der.subarray(signature.start + 1, signature.end),
    issuer: whole(issuer), subject: whole(subject), key: whole(key), from, until,
  };
}

function date(bytes, tag) {
  let text = new TextDecoder().decode(bytes);
  if (tag === 0x17) text = (Number(text.slice(0, 2)) < 50 ? "20" : "19") + text;
  const [, y, mo, d, h, mi, s] = text.match(/^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)?/) ?? [];
  return Date.UTC(y, mo - 1, d, h, mi, s ?? 0);
}

const curve = (cert) => (has(cert.key, OID.p384) ? "P-384" : has(cert.key, OID.p256) ? "P-256" : null);
const publicKey = (cert) => crypto.subtle.importKey("spki", cert.key, { name: "ECDSA", namedCurve: curve(cert) }, false, ["verify"]);

async function isSigned(child, parent) {
  const hash = has(child.algorithm, OID.sha384) ? "SHA-384" : has(child.algorithm, OID.sha256) ? "SHA-256" : null;
  if (!hash || !curve(parent)) return false;
  const size = curve(parent) === "P-384" ? 48 : 32;
  // Certificates hold the two numbers of a signature as DER; Web Crypto wants them side by side.
  const raw = new Uint8Array(size * 2);
  children(child.signature, node(child.signature, 0)).forEach((part, i) => {
    let number = child.signature.subarray(part.start, part.end);
    while (number.length > size && number[0] === 0) number = number.subarray(1);
    raw.set(number, size * (i + 1) - number.length);
  });
  return crypto.subtle.verify({ name: "ECDSA", hash }, await publicKey(parent), raw, child.tbs);
}
