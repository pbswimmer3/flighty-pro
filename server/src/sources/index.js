// What a source is. Swap FlightByte for another by writing one more file with
// the same things and naming it in worker.js: the app never finds out.
//
//   name, isReady
//   search({ code, number, day, from }) -> { legs: [snapshot], others: [airport] }
//   follow(snapshot, webhookURL) -> id. This costs money. If it throws and
//     `isRefusal` is false, nobody knows whether the follow was made.
//   find(snapshot, webhookURL) -> the id of a follow already made, or null. Free
//   pause(id), resume(id): stop and restart its messages, at no cost
//   unfollow(id)
//   readWebhook(headers, raw, now) -> { eventID, followID, isLast, isStopped, snapshot } or null
//   check() -> "ok", or what is wrong with the key
//
// A free source has one: improve(snapshot, ctx) -> snapshot.

export class SourceError extends Error {
  /**
   * @param pause milliseconds during which asking again can't work
   * @param full milliseconds during which it takes no new follows; the rest works
   */
  constructor(reason, { status, pause, full } = {}) {
    super(reason);
    this.reason = reason;
    this.status = status;
    this.pause = pause;
    this.full = full;
  }

  /** A clear no: whatever was asked for wasn't done. A server error or a lost answer isn't one. */
  get isRefusal() { return this.status >= 400 && this.status < 500 && this.status !== 408 && this.status !== 409; }
}
