#!/usr/bin/env python3
"""Fail when a tracked file, a tracked path, or the pull request text has a
forbidden word.

The words are kept as SHA-256 hashes in `.github/forbidden-terms.sha256`, so
the list itself does not show them. Each line is `<sha256>  <label>`; `#`
starts a comment. A word matches case-insensitively, as a whole token: text
is split on anything that is not a letter or digit, and camelCase is split
too, so `foo_bar`, `foo-bar`, `foo.bar` and `fooBar` all contain `foo`.

  python3 .github/forbidden-terms.py            # check the tree
  python3 .github/forbidden-terms.py --hash W   # print the line to add for W

The pull request title and body are checked when PR_TITLE or PR_BODY is set.
Binary files (a NUL byte in the first 8 KiB) are skipped.
"""

import hashlib
import os
import re
import subprocess
import sys

CONFIG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "forbidden-terms.sha256")
PLAIN = re.compile(r"[a-z0-9]+")
CAMEL = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|[0-9]+")


def digest(word):
    return hashlib.sha256(word.lower().encode("utf-8")).hexdigest()


def load(path):
    hashes = {}
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            line = line.split("#", 1)[0].strip()
            if not line:
                continue
            h, _, label = line.partition(" ")
            if not re.fullmatch(r"[0-9a-f]{64}", h):
                sys.exit(f"{path}:{n}: not a SHA-256 hex digest")
            hashes[h] = label.strip() or h[:12]
    if not hashes:
        sys.exit(f"{path}: no hashes")
    return hashes


def tokens(text):
    found = set(PLAIN.findall(text.lower()))
    found.update(t.lower() for t in CAMEL.findall(text))
    return found


def hits(text, hashes):
    return sorted({hashes[d] for d in map(digest, tokens(text)) if d in hashes})


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--hash":
        print(f"{digest(sys.argv[2])}  <label>")
        return 0
    hashes = load(CONFIG)
    bad = []
    files = subprocess.run(
        ["git", "ls-files", "-z"], check=True, capture_output=True
    ).stdout.decode("utf-8", "surrogateescape").split("\0")
    for path in filter(None, files):
        for label in hits(path, hashes):
            bad.append(f"{path}: path has {label}")
        if not os.path.isfile(path) or os.path.islink(path):
            continue
        with open(path, "rb") as f:
            data = f.read()
        if b"\0" in data[:8192]:
            continue
        text = data.decode("utf-8", "replace")
        for n, line in enumerate(text.splitlines(), 1):
            for label in hits(line, hashes):
                bad.append(f"{path}:{n}: {label}")
    for name in ("PR_TITLE", "PR_BODY"):
        for n, line in enumerate(os.environ.get(name, "").splitlines(), 1):
            for label in hits(line, hashes):
                bad.append(f"pull request {name[3:].lower()} line {n}: {label}")
    for b in bad:
        print(b)
    print(f"forbidden-terms: {len(bad)} finding(s) in {sum(1 for p in files if p)} tracked files")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
