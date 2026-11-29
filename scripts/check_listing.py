#!/usr/bin/env python3
"""Check docs/store/listing.md field lengths.

Each field is a "### <Field> (<limit>)" heading followed by a ```text fenced block.
Counts characters (Keywords: UTF-8 bytes). Exit 1 if any field is over or missing.
Usage: python scripts/check_listing.py [--write] [path ...]
  --write  also rewrite each field's "Count: **N / limit unit**" line from the
           real count, so no count is ever typed by hand.
Default paths: listing.md and review-notes.md (required fields are checked in
listing.md only).
"""
import re
import sys
from pathlib import Path

STORE = Path(__file__).resolve().parent.parent / "docs" / "store"
DEFAULT = [STORE / "listing.md", STORE / "review-notes.md"]
COUNT = re.compile(r"^Count: \*\*[\d,]+ / ([\d,]+)([^*]*)\*\*", re.M)
REQUIRED = ["Name", "Subtitle", "Promotional Text", "Description", "Keywords", "What's New"]
HEAD = re.compile(r"^###\s+(.+?)\s*\((?:[^)]*?)(\d[\d,]*)[^)]*\)\s*$")
FENCE = re.compile(r"```text[ \t]*\r?\n(.*?)\r?\n?```", re.S)


def parse(text):
    fields, pos = [], 0
    lines = text.splitlines(keepends=True)
    offs = []
    for ln in lines:
        offs.append(pos)
        pos += len(ln)
    for i, ln in enumerate(lines):
        m = HEAD.match(ln.rstrip("\r\n"))
        if not m:
            continue
        end = len(text)
        for j in range(i + 1, len(lines)):
            if lines[j].startswith("#"):
                end = offs[j]
                break
        start = offs[i] + len(ln)
        fm = FENCE.search(text[start:end])
        if fm:
            fields.append((m.group(1).strip(), int(m.group(2).replace(",", "")), fm.group(1),
                           start + fm.end(), end))
    return fields


def count(name, body):
    body = body.replace("\r\n", "\n")
    is_kw = name.lower().startswith("keyword") or name.lower().startswith("app review notes")
    return (len(body.encode("utf-8")) if is_kw else len(body)), is_kw


def check(path, write, required):
    if not path.exists():
        print(f"ERROR: {path} does not exist yet.")
        return True
    text = path.read_text(encoding="utf-8")
    fields = parse(text)
    if not fields:
        print(f"ERROR: no '### Field (limit)' + ```text blocks found in {path}.")
        return True
    bad = False
    print(f"{path.name}")
    print(f"{'Field':<24}{'Count':>7}{'Limit':>7}  Status")
    edits = []
    for name, limit, body, after, end in fields:
        n, in_bytes = count(name, body)
        ok = n <= limit
        bad |= not ok
        print(f"{name + (' (bytes)' if in_bytes else ''):<24}{n:>7}{limit:>7}  {'OK' if ok else 'OVER'}")
        if re.search("flighty", body, re.I):
            print(f"  WARNING: '{name}' mentions Flighty")
        cm = COUNT.search(text, after, end)
        if cm:
            edits.append((cm.start(), cm.end(), f"Count: **{n} / {cm.group(1)}{cm.group(2)}**"))
    if write:
        for a, b, new in reversed(edits):
            text = text[:a] + new + text[b:]
        path.write_text(text, encoding="utf-8")
        print(f"  wrote {len(edits)} count line(s)")
    if required:
        have = {f[0].lower() for f in fields}
        for req in REQUIRED:
            if req.lower() not in have:
                print(f"MISSING required field: {req}")
                bad = True
    return bad


def main():
    args = sys.argv[1:]
    write = "--write" in args
    paths = [Path(a) for a in args if a != "--write"] or DEFAULT
    bad = False
    for path in paths:
        bad |= check(path, write, required=path.name == "listing.md")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
