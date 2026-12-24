// The only way anything is written to a log.
//
// A line may say what happened and how it went. It may not carry a flight, a
// person or a token: those names aren't on the list, so they are dropped even
// if someone passes them by mistake.

const ALLOWED = new Set(["status", "code", "source", "ms", "count", "kind", "reason"]);

export function logger(write = console.log) {
  return (event, fields = {}) => {
    const line = { event };
    for (const [name, value] of Object.entries(fields)) {
      if (ALLOWED.has(name) && (typeof value === "number" || /^[\w .-]{1,60}$/.test(String(value)))) line[name] = value;
    }
    write(JSON.stringify(line));
  };
}
