"""Widen the app part of a batch_ref from digits to lowercase letters/digits in Python code.

Applied to live Lambda bundles and the ingestion worker image (their code is ahead of git),
so it edits only the exact regex literals below and leaves everything else as deployed.

    python3 app_id_letters_patch.py <dir> [<dir> ...]

Prints each change; exits 1 if a numeric-only batch_ref app rule is still left.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

D = "\\d"  # built up so this file never matches its own patterns
SUBSTITUTIONS = [
    # ingestion: _check_forward_source_route
    ("-([0-9]+)-[0-9a-f]{12}", "-([a-z0-9]+)-[0-9a-f]{12}"),
    # landing intake_projection.BATCH_REF_APP
    (D + "{6})-(" + D + "+)-([0-9a-f]{12})", D + "{6})-([a-z0-9]+)-([0-9a-f]{12})"),
    # landing upload_revoke.BATCH_REF_RE, recover_customer_blocked._BATCH_REF
    (D + "{6}-(" + D + "+)-[0-9a-f]{12}", D + "{6}-([a-z0-9]+)-[0-9a-f]{12}"),
    ("<numeric" + "_app_id>", "<app_id: lowercase letters/digits>"),
]
LEFT = re.compile(r"\(\[0-9\]\+\)-\[0-9a-f\]\{12\}|\(\\d\+\)-\(?\[0-9a-f\]\{12\}")
SELF = Path(__file__).resolve()


def patch(root: Path) -> list[str]:
    left = []
    for path in sorted(root.rglob("*.py")):
        if "site-packages" in path.parts or path.resolve() == SELF:
            continue
        text = path.read_text()
        new = text
        for old, repl in SUBSTITUTIONS:
            if old in new:
                print(f"{path}: {old!r} x{new.count(old)}")
                new = new.replace(old, repl)
        if new != text:
            path.write_text(new)
        if LEFT.search(new):
            left.append(str(path))
    return left


if __name__ == "__main__":
    remaining = [p for d in sys.argv[1:] for p in patch(Path(d))]
    if remaining:
        print("numeric-only app rule left in:", *remaining, sep="\n  ")
        sys.exit(1)
