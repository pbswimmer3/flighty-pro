// What one person may do, in one place. What the server may spend for everyone
// together is in the table `switches`, written by deploy.js: see usage.js.

const number = (value, fallback) => (/^\d{1,9}$/.test(value ?? "") ? Number(value) : fallback);

export function config(env) {
  return {
    bundleID: env.BUNDLE_ID || "com.personal.flightdeck",
    productID: env.PRODUCT_ID || "com.personal.flightdeck.live.yearly",

    // What a subscription includes: live flights that leave in one month. It is
    // promised wherever the subscription is sold; test/texts.test.js has the list.
    flightsPerBuyer: number(env.FLIGHTS_PER_BUYER, 10),
    // Apple keeps two bits per iPhone, so this can't be more than 3.
    freeFlights: Math.min(number(env.FREE_FLIGHTS, 2), 3),

    // One person, one day. Searches count as many as the lookups they take.
    requestsPerPerson: number(env.REQUESTS_PER_PERSON, 600),
    searchesPerPerson: number(env.SEARCHES_PER_PERSON, 10),
    searchesPerBuyer: number(env.SEARCHES_PER_BUYER, 40),
    // Everyone at one internet address, together, without a subscription.
    searchesPerAddress: number(env.SEARCHES_PER_ADDRESS, 10),
    followsPerPerson: number(env.FOLLOWS_PER_PERSON, 20),
    // One person, at any moment.
    openFollows: number(env.OPEN_FOLLOWS, 20),

    // Set only by local/serve.js. A deployed server must never have these.
    allowSimulator: env.ALLOW_SIMULATOR === "1",
    allowXcodePurchases: env.ALLOW_XCODE_PURCHASES === "1",
    // Purchases in TestFlight and by App Review say "Sandbox". Nobody who has the
    // app from the App Store can make one.
    allowSandboxPurchases: env.ALLOW_SANDBOX_PURCHASES === "1",
  };
}

export const MINUTE = 60_000;
export const HOUR = 60 * MINUTE;
export const DAY = 24 * HOUR;

// The data source has live records from this long before departure.
export const LIVE_LEAD = 48 * HOUR;
// A follow that has been starting for this long never got an answer.
export const STUCK = 10 * MINUTE;

// What the privacy policy promises, less the hour until the timer next deletes:
// a flight goes two days after it lands, and `ends_at` is two hours after that;
// a copy of the app 400 days after its last use, a subscription 400 days after
// its end.
export const KEEP_AFTER = 45 * HOUR;
// A month's count stays for as long as its last flights can still be followed
// (`isInReach`), and a day's count for one more day.
export const KEEP_MONTH = 4 * DAY;
export const KEEP_UNUSED = 400 * DAY - HOUR;
