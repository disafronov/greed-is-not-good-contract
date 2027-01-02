#!/usr/bin/env python3
"""Fail an integration run when a captured Godot log reports a fault.

A zero exit code is not proof that a run was healthy: Godot can finish while
printing GDScript, resource, network-path or RPC failures. This scanner is the
single implementation used by the export check and by the shell integration
scripts, so a new fault marker is added in one place.

A negative scenario may print one diagnostic on purpose. Name it with
`--allow <substring>` at that call site instead of weakening the shared list.
Prefer `--allow-count-in GLOB:COUNT:SUBSTRING` for a bounded number of expected
lines, so a repeated instance of the same diagnostic still fails the run.
"""

from __future__ import annotations

import argparse
from fnmatch import fnmatch
from pathlib import Path
import sys

# Messages that never appear in a healthy run. `ERROR:` is included on purpose:
# an unexpected engine or script error must fail the check, and the one expected
# failure is allowed explicitly by the caller.
FAULT_MARKERS = (
    "ERROR:",
    "SCRIPT ERROR:",
    "Parse Error:",
    "Invalid RPC",
    "RPC error",
    "Failed to load resource",
    "The rpc node checksum failed",
    "Failed to get path from RPC",
    "Invalid packet received",
)


def scan_log(
    path: Path,
    allowed: tuple[str, ...] = (),
    limited: tuple[tuple[str, int], ...] = (),
) -> list[str]:
    """Return one line per fault in `path`, skipping explicitly allowed lines.

    `allowed` skips every occurrence of a substring. `limited` skips at most the
    given number of occurrences; a further matching line is a fault, so an
    expected one-off diagnostic cannot hide a repeated unexpected failure.
    """
    faults: list[str] = []
    counts: dict[str, int] = {}
    text = path.read_text(encoding="utf-8", errors="replace")
    for number, line in enumerate(text.splitlines(), 1):
        if any(allowed_text in line for allowed_text in allowed):
            continue
        skipped = False
        for allowed_text, limit in limited:
            if allowed_text not in line:
                continue
            counts[allowed_text] = counts.get(allowed_text, 0) + 1
            if counts[allowed_text] <= limit:
                skipped = True
            break
        if skipped:
            continue
        lowered = line.lower()
        for marker in FAULT_MARKERS:
            if marker.lower() in lowered:
                faults.append(f"{path}:{number}: {line.strip()}")
                break
    return faults


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path)
    parser.add_argument(
        "--allow",
        action="append",
        default=[],
        help="substring of a line this run prints on purpose",
    )
    parser.add_argument(
        "--allow-in",
        action="append",
        default=[],
        metavar="GLOB:SUBSTRING",
        help="same, only for logs whose file name matches the glob",
    )
    parser.add_argument(
        "--allow-count-in",
        action="append",
        default=[],
        metavar="GLOB:COUNT:SUBSTRING",
        help="allow at most COUNT matching lines in logs whose name matches GLOB",
    )
    arguments = parser.parse_args(argv)
    scoped: list[tuple[str, str]] = []
    for rule in arguments.allow_in:
        glob, separator, substring = rule.partition(":")
        if not separator:
            parser.error(f"--allow-in needs GLOB:SUBSTRING, got {rule!r}")
        scoped.append((glob, substring))
    limited: list[tuple[str, int, str]] = []
    for rule in arguments.allow_count_in:
        glob, separator, rest = rule.partition(":")
        count_text, second_separator, substring = rest.partition(":")
        if not separator or not second_separator:
            parser.error(f"--allow-count-in needs GLOB:COUNT:SUBSTRING, got {rule!r}")
        try:
            count = int(count_text)
        except ValueError:
            parser.error(f"--allow-count-in COUNT is not an integer: {rule!r}")
        if count < 0:
            parser.error(f"--allow-count-in COUNT is negative: {rule!r}")
        limited.append((glob, count, substring))
    faults: list[str] = []
    for log in arguments.logs:
        if not log.is_file():
            faults.append(f"{log}: missing log")
            continue
        allowed = tuple(arguments.allow) + tuple(
            substring for glob, substring in scoped if fnmatch(log.name, glob)
        )
        limited_here = tuple(
            (substring, count)
            for glob, count, substring in limited
            if fnmatch(log.name, glob)
        )
        faults.extend(scan_log(log, allowed, limited_here))
    for fault in faults:
        print(f"LOG_FAULT {fault}", file=sys.stderr)
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
