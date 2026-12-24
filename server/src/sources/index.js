// What a source is. Swap FlightByte for another by writing one more file with
// the same five things and naming it in worker.js: the app never finds out.
//
//   name, isReady
//   search({ code, number, day, from }) -> { legs: [snapshot], others: [airport] }
//   follow(snapshot, webhookURL) -> id
//   unfollow(id)
//   readWebhook(headers, raw, now) -> { eventID, followID, isLast, snapshot } or null
//
// A free source has one: improve(snapshot, ctx) -> snapshot.

export class SourceError extends Error {
  /** @param pause milliseconds during which asking again can't work */
  constructor(reason, { status, pause } = {}) {
    super(reason);
    this.reason = reason;
    this.status = status;
    this.pause = pause;
  }
}
