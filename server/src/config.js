// Every number that decides what this costs, in one place. The defaults fit
// FlightByte's free plan and make no paid call at all until PAID_CALLS is "on".

const number = (value, fallback) => (Number.isFinite(Number(value)) && value !== undefined && value !== "" ? Number(value) : fallback);

export function config(env) {
  return {
    bundleID: env.BUNDLE_ID || "com.personal.flightdeck",
    productID: env.PRODUCT_ID || "com.personal.flightdeck.live.yearly",
    publicURL: (env.PUBLIC_URL || "").replace(/\/$/, ""),

    // The switch. Anything but "on" stops all paid lookups and follows.
    paidCalls: env.PAID_CALLS === "on",
    // Day of the month on which the data plan's month starts.
    budgetDay: number(env.BUDGET_DAY, 1),
    lookupsPerMonth: number(env.LOOKUPS_PER_MONTH, 100),
    lookupsPerDay: number(env.LOOKUPS_PER_DAY, 20),
    followsPerMonth: number(env.FOLLOWS_PER_MONTH, 3),

    // One person, one day.
    requestsPerPerson: number(env.REQUESTS_PER_PERSON, 600),
    searchesPerPerson: number(env.SEARCHES_PER_PERSON, 10),
    searchesPerBuyer: number(env.SEARCHES_PER_BUYER, 40),
    followsPerPerson: number(env.FOLLOWS_PER_PERSON, 10),
    // One person, at any moment.
    openFollows: number(env.OPEN_FOLLOWS, 20),

    // Apple keeps two bits per iPhone, so this can't be more than 3.
    freeFlights: Math.min(number(env.FREE_FLIGHTS, 2), 3),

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
// Kept this long after landing, then deleted.
export const KEEP_AFTER = 48 * HOUR;
