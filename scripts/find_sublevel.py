#!/usr/bin/env python3
"""Print the newest first-parent commit of <ref> whose Makefile has SUBLEVEL = <n>."""
import re
import subprocess
import sys


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def sublevel(commit):
    m = re.search(r"^SUBLEVEL = (\d+)$", git("show", commit + ":Makefile"), re.M)
    return int(m.group(1)) if m else None


def main():
    ref, n = sys.argv[1], int(sys.argv[2])
    tip = git("rev-parse", ref).strip()
    if sublevel(tip) == n:
        print(tip)
        return
    changes = git("log", "--first-parent", "--format=%H", tip, "--", "Makefile").split()
    newer = None
    for c in changes:
        s = sublevel(c)
        if s == n and newer:
            print(git("rev-parse", newer + "^1").strip())
            return
        if s is not None and s < n:
            break
        newer = c
    sys.exit(1)


if __name__ == "__main__":
    main()
