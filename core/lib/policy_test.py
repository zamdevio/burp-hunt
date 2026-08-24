#!/usr/bin/env python3
"""Unit tests for lib.policy (no Burp / no private projects required)."""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
CORE_ROOT = REPO_ROOT / "core"
sys.path.insert(0, str(CORE_ROOT))

from lib.policy import (  # noqa: E402
    PolicyEngine,
    ProjectPolicy,
    check_host_for_project,
    check_http_for_project,
    mutate_allowed,
)

_SAMPLE_POLICY = """\
project: demo
version: 1
hosts:
  allow:
    - allowed.test
actions:
  passive: true
  replay: true
  mutate: true
  destructive: false
limits:
  max_response_bytes: 1048576
destructive:
  require_env: BURP_ALLOW_DESTRUCTIVE
  http:
    - method: POST
      path: /admin/wipe
"""


def _write_policy(tmp: str, body: str = _SAMPLE_POLICY) -> Path:
    project = Path(tmp) / "demo"
    (project / "config").mkdir(parents=True)
    (project / "config" / "policy.yml").write_text(body, encoding="utf-8")
    return project


class PolicyTests(unittest.TestCase):
    def test_allows_listed_host(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            decision = check_host_for_project("allowed.test", root)
            self.assertTrue(decision.allowed)

    def test_blocks_other_host(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            decision = check_host_for_project("evil.example.com", root)
            self.assertFalse(decision.allowed)

    def test_mutate_enabled(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            self.assertTrue(mutate_allowed(root))

    def test_destructive_blocked_without_env(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            policy = ProjectPolicy.from_file(root / "config" / "policy.yml")
            engine = PolicyEngine(policy)
            os.environ.pop("BURP_ALLOW_DESTRUCTIVE", None)
            decision = engine.evaluate_tool(
                "send_http1_request",
                {
                    "targetHostname": "allowed.test",
                    "targetPort": 443,
                    "usesHttps": True,
                    "content": "POST /admin/wipe HTTP/1.1\r\nHost: allowed.test\r\n\r\n{}",
                },
            )
            self.assertFalse(decision.allowed)
            self.assertIn("destructive", decision.reason)

    def test_destructive_allowed_with_env(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            policy = ProjectPolicy.from_file(root / "config" / "policy.yml")
            engine = PolicyEngine(policy)
            os.environ["BURP_ALLOW_DESTRUCTIVE"] = "1"
            try:
                decision = engine.evaluate_tool(
                    "send_http1_request",
                    {
                        "targetHostname": "allowed.test",
                        "targetPort": 443,
                        "usesHttps": True,
                        "content": "POST /admin/wipe HTTP/1.1\r\nHost: allowed.test\r\n\r\n{}",
                    },
                )
                self.assertTrue(decision.allowed)
            finally:
                os.environ.pop("BURP_ALLOW_DESTRUCTIVE", None)

    def test_mutate_allows_non_destructive_post(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            policy = ProjectPolicy.from_file(root / "config" / "policy.yml")
            engine = PolicyEngine(policy)
            os.environ.pop("BURP_ALLOW_DESTRUCTIVE", None)
            decision = engine.evaluate_tool(
                "send_http1_request",
                {
                    "targetHostname": "allowed.test",
                    "targetPort": 443,
                    "usesHttps": True,
                    "content": "POST /api/login HTTP/1.1\r\nHost: allowed.test\r\n\r\n",
                },
            )
            self.assertTrue(decision.allowed)
            http = check_http_for_project("POST", "/api/login", root)
            self.assertTrue(http.allowed)

    def test_passive_tool_no_host(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = _write_policy(tmp)
            policy = ProjectPolicy.from_file(root / "config" / "policy.yml")
            engine = PolicyEngine(policy)
            decision = engine.evaluate_tool("url_encode", {"content": "hello world"})
            self.assertTrue(decision.allowed)

    def test_custom_policy_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "demo"
            (project / "config").mkdir(parents=True)
            (project / "config" / "policy.yml").write_text(
                "project: demo\nversion: 1\nhosts:\n  allow:\n    - allowed.test\nactions:\n  replay: true\n",
                encoding="utf-8",
            )
            ok = check_host_for_project("allowed.test", project)
            bad = check_host_for_project("blocked.test", project)
            self.assertTrue(ok.allowed)
            self.assertFalse(bad.allowed)

    def test_temp_policy_mutate_false_blocks_post(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "locked"
            (project / "config").mkdir(parents=True)
            (project / "config" / "policy.yml").write_text(
                "project: locked\nversion: 1\nhosts:\n  allow:\n    - locked.test\n"
                "actions:\n  mutate: false\n  destructive: false\n",
                encoding="utf-8",
            )
            policy = ProjectPolicy.from_file(project / "config" / "policy.yml")
            engine = PolicyEngine(policy)
            decision = engine.evaluate_tool(
                "send_http1_request",
                {
                    "targetHostname": "locked.test",
                    "content": "POST /api/x HTTP/1.1\r\nHost: locked.test\r\n\r\n",
                },
            )
            self.assertFalse(decision.allowed)
            self.assertIn("mutate", decision.reason)


if __name__ == "__main__":
    raise SystemExit(unittest.main())
