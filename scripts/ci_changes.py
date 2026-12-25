"""Decides which CI jobs a change needs (.github/workflows/ci.yml).

    git diff --name-only --no-renames BASE HEAD | python scripts/ci_changes.py
    python scripts/ci_changes.py --all            # no usable base: run everything
    python scripts/ci_changes.py --scheduled      # weekly run: nothing changed, but advisories may have

Prints one `name=true|false` line per job group, in the format of $GITHUB_OUTPUT. The secret scan is not listed:
it always runs, because a secret can be in any file. When a new top-level folder gets tests or code, add it here.
"""

from __future__ import annotations

import sys
from fnmatch import fnmatch

GROUPS = ("backend", "agent", "frontend", "audit", "sbom", "analysis")

MANIFESTS = ("backend/pom.xml", "frontend/package.json", "frontend/package-lock.json", "agent/requirements*.txt")

RULES: dict[str, tuple[str, ...]] = {
    "backend": ("backend/*",),
    # the agent's tests run against the tables and roles the backend's migrations create
    "agent": ("agent/*", "backend/src/main/resources/db/migration/*"),
    "frontend": ("frontend/*",),
    "audit": MANIFESTS + ("scripts/audit_dependencies.py", "scripts/audit-allowlist.json"),
    "sbom": MANIFESTS + ("scripts/generate_sbom.py",),
    "analysis": ("backend/src/main/*", "agent/app/*", "frontend/src/*", "scripts/*"),
}

# A change to how CI itself works is checked by running all of it.
RUN_EVERYTHING = (".github/workflows/*", "scripts/ci_changes.py")


def decide(paths: list[str]) -> dict[str, bool]:
    paths = [p.strip() for p in paths if p.strip()]
    if any(fnmatch(p, pattern) for p in paths for pattern in RUN_EVERYTHING):
        return dict.fromkeys(GROUPS, True)
    code = [p for p in paths if not p.endswith(".md")]  # documentation alone needs no build
    # fnmatch's "*" also matches "/", so "backend/*" covers the whole tree
    return {g: any(fnmatch(p, pattern) for p in code for pattern in RULES[g]) for g in GROUPS}


def main(argv: list[str]) -> None:
    if "--all" in argv:
        result = dict.fromkeys(GROUPS, True)
    elif "--scheduled" in argv:
        result = {g: g == "audit" for g in GROUPS}
    else:
        result = decide(sys.stdin.read().splitlines())
    for group, needed in result.items():
        print(f"{group}={'true' if needed else 'false'}")


if __name__ == "__main__":
    main(sys.argv[1:])
