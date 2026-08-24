#!/usr/bin/env python3
"""CLI for shell scripts to query project policy."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "core"))

from lib.policy import (  # noqa: E402
    PolicyEngine,
    ProjectPolicy,
    check_host_for_project,
    check_http_for_project,
    destructive_allowed,
    mutate_allowed,
    normalize_host,
    resolve_policy_path,
)


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Project policy CLI — host checks and destructive gates",
        epilog="Examples:\n"
        "  %(prog)s resolve\n"
        "  %(prog)s check-host api.example.com --project-root projects/mytarget\n"
        "  %(prog)s destructive-allowed --project-root projects/mytarget",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_resolve = sub.add_parser("resolve", help="Print active policy path")
    p_resolve.add_argument("--project-root", type=Path, help="Project directory")

    p_host = sub.add_parser("check-host", help="Exit 0 if host is allowed")
    p_host.add_argument("host")
    p_host.add_argument("--project-root", type=Path, required=True)

    p_dest = sub.add_parser("destructive-allowed", help="Exit 0 if destructive actions unlocked")
    p_dest.add_argument("--project-root", type=Path, required=True)

    p_mut = sub.add_parser("mutate-allowed", help="Exit 0 if mutate (POST/PUT/DELETE) allowed")
    p_mut.add_argument("--project-root", type=Path, required=True)

    p_http = sub.add_parser("check-http", help="Exit 0 if HTTP method+path allowed")
    p_http.add_argument("method")
    p_http.add_argument("path")
    p_http.add_argument("--project-root", type=Path, required=True)

    p_eval = sub.add_parser("evaluate", help="Evaluate tool call (debug)")
    p_eval.add_argument("tool")
    p_eval.add_argument("--host", default="")
    p_eval.add_argument("--project-root", type=Path)

    args = ap.parse_args()

    if args.cmd == "resolve":
        if args.project_root:
            path = args.project_root / "config" / "policy.yml"
        else:
            path = resolve_policy_path()
        if path and Path(path).is_file():
            print(path)
            return 0
        print("no policy", file=sys.stderr)
        return 1

    if args.cmd == "check-host":
        decision = check_host_for_project(normalize_host(args.host), args.project_root)
        if decision.allowed:
            return 0
        print(decision.reason, file=sys.stderr)
        return 2

    if args.cmd == "destructive-allowed":
        return 0 if destructive_allowed(args.project_root) else 1

    if args.cmd == "mutate-allowed":
        return 0 if mutate_allowed(args.project_root) else 1

    if args.cmd == "check-http":
        decision = check_http_for_project(args.method, args.path, args.project_root)
        if decision.allowed:
            return 0
        print(decision.reason, file=sys.stderr)
        return 2

    if args.cmd == "evaluate":
        if args.project_root:
            policy_path = args.project_root / "config" / "policy.yml"
            engine = PolicyEngine(ProjectPolicy.from_file(policy_path))
        else:
            engine = PolicyEngine.load()
        arguments = {}
        if args.host:
            arguments["targetHostname"] = args.host
        decision = engine.evaluate_tool(args.tool, arguments)
        print(f"allowed={decision.allowed} reason={decision.reason}")
        return 0 if decision.allowed else 2

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
