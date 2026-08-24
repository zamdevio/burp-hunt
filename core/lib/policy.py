"""Project policy loader and enforcement for Burp MCP bridge and scripts."""

from __future__ import annotations

import fnmatch
import json
import os
import re
import time
from collections import deque
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from urllib.parse import urlparse

import yaml

REPO_ROOT = Path(__file__).resolve().parents[2]

PASSIVE_TOOLS = frozenset(
    {
        "url_encode",
        "url_decode",
        "base64_encode",
        "base64_decode",
        "get_proxy_http_history",
        "get_proxy_http_history_regex",
        "get_scanner_issues",
        "get_scanner_issue",
        "list_scan_issues",
    }
)

SCAN_TOOLS = frozenset(
    {
        "start_active_scan",
        "do_active_scan",
        "scan",
        "active_scan",
        "passive_scan",
    }
)

MUTATING_METHODS = frozenset({"POST", "PUT", "DELETE", "PATCH"})

REPLAY_TOOLS = frozenset(
    {
        "send_http1_request",
        "send_http2_request",
        "create_repeater_tab",
        "send_to_intruder",
    }
)

DEFAULT_LIMITS = {
    "max_response_bytes": 1_048_576,
    "max_requests_per_minute": 60,
}

DEFAULT_ACTIONS = {
    "passive": True,
    "replay": True,
    "mutate": True,
    "active_scan": False,
    "destructive": False,
}


class PolicyViolation(Exception):
    """Raised when an action is blocked by project policy."""


@dataclass
class PolicyDecision:
    allowed: bool
    reason: str = ""
    action_class: str = "unknown"
    host: str | None = None
    tool: str = ""


@dataclass
class ProjectPolicy:
    project: str
    version: int
    path: Path
    hosts_allow: list[str] = field(default_factory=list)
    hosts_deny: list[str] = field(default_factory=list)
    actions: dict[str, bool] = field(default_factory=lambda: dict(DEFAULT_ACTIONS))
    limits: dict[str, int] = field(default_factory=lambda: dict(DEFAULT_LIMITS))
    destructive_require_env: str = "BURP_ALLOW_DESTRUCTIVE"
    destructive_http: list[dict[str, str]] = field(default_factory=list)
    audit_subdir: str = "logs/burp-mcp"

    @classmethod
    def from_file(cls, path: Path) -> ProjectPolicy:
        raw = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
        hosts = raw.get("hosts") or {}
        actions = dict(DEFAULT_ACTIONS)
        actions.update(raw.get("actions") or {})
        limits = dict(DEFAULT_LIMITS)
        limits.update(raw.get("limits") or {})
        destructive = raw.get("destructive") or {}
        logging_cfg = raw.get("logging") or {}
        return cls(
            project=str(raw.get("project") or path.parents[1].name),
            version=int(raw.get("version") or 1),
            path=path,
            hosts_allow=[str(h).lower() for h in hosts.get("allow") or []],
            hosts_deny=[str(h).lower() for h in hosts.get("deny") or []],
            actions=actions,
            limits=limits,
            destructive_require_env=str(destructive.get("require_env") or "BURP_ALLOW_DESTRUCTIVE"),
            destructive_http=list(destructive.get("http") or []),
            audit_subdir=str(logging_cfg.get("audit_subdir") or "logs/burp-mcp"),
        )

    @property
    def project_root(self) -> Path:
        return self.path.parent.parent

    def audit_dir(self) -> Path:
        d = self.project_root / self.audit_subdir
        d.mkdir(parents=True, exist_ok=True)
        return d


def normalize_host(value: str) -> str:
    value = value.strip().lower()
    if "://" in value:
        value = urlparse(value).hostname or value
    return value.split(":")[0]


def host_matches(pattern: str, host: str) -> bool:
    pattern = normalize_host(pattern)
    host = normalize_host(host)
    if pattern.startswith("*."):
        suffix = pattern[1:]
        return host == pattern[2:] or host.endswith(suffix)
    return fnmatch.fnmatch(host, pattern) or host == pattern


def extract_host_from_tool_args(tool: str, arguments: dict[str, Any]) -> str | None:
    for key in ("targetHostname", "hostname", "host"):
        if arguments.get(key):
            return normalize_host(str(arguments[key]))

    for key in ("url", "targetUrl", "target_url"):
        if arguments.get(key):
            parsed = urlparse(str(arguments[key]))
            if parsed.hostname:
                return normalize_host(parsed.hostname)

    content = arguments.get("content") or arguments.get("request") or arguments.get("httpRequest")
    if isinstance(content, str):
        for line in content.splitlines():
            if line.lower().startswith("host:"):
                return normalize_host(line.split(":", 1)[1])
        match = re.search(r"https?://([^/\s:]+)", content, re.I)
        if match:
            return normalize_host(match.group(1))
    return None


def parse_http_request_line(content: str) -> tuple[str, str] | None:
    for line in content.splitlines():
        line = line.strip("\r")
        if not line:
            continue
        parts = line.split()
        if len(parts) >= 2 and parts[0].isalpha():
            method = parts[0].upper()
            path = parts[1].split("?", 1)[0]
            return method, path
        break
    return None


def tool_action_class(tool: str) -> str:
    name = tool.lower()
    if name in PASSIVE_TOOLS:
        return "passive"
    if name in SCAN_TOOLS or "scan" in name:
        return "active_scan"
    if name in REPLAY_TOOLS or "send" in name or "repeater" in name:
        return "replay"
    return "passive"


class PolicyEngine:
    def __init__(self, policy: ProjectPolicy | None) -> None:
        self.policy = policy
        self._request_times: deque[float] = deque()

    @classmethod
    def load(cls) -> PolicyEngine:
        path = resolve_policy_path()
        if path is None or not path.is_file():
            return cls(None)
        return cls(ProjectPolicy.from_file(path))

    def check_host(self, host: str | None) -> PolicyDecision:
        if self.policy is None:
            return PolicyDecision(True, "no policy loaded", host=host)
        if not host:
            return PolicyDecision(True, "no host in request", host=host)

        host = normalize_host(host)
        for allow in self.policy.hosts_allow:
            if host_matches(allow, host):
                return PolicyDecision(True, f"host {host!r} allowed", host=host)
        for deny in self.policy.hosts_deny:
            if host_matches(deny, host):
                return PolicyDecision(
                    False,
                    f"host {host!r} matches deny pattern {deny!r}",
                    host=host,
                )
        if not self.policy.hosts_allow:
            return PolicyDecision(True, "empty allow list — allow all non-denied", host=host)
        return PolicyDecision(
            False,
            f"host {host!r} not in allow list for project {self.policy.project}",
            host=host,
        )

    def destructive_unlocked(self) -> bool:
        if self.policy is None:
            return False
        env_name = self.policy.destructive_require_env
        return bool(os.environ.get(env_name, "").strip())

    def is_destructive_http(self, method: str, path: str) -> bool:
        if self.policy is None:
            return False
        method = method.upper()
        for rule in self.policy.destructive_http:
            rule_method = str(rule.get("method", "*")).upper()
            rule_path = str(rule.get("path") or rule.get("path_prefix") or "")
            if rule_method not in ("*", method):
                continue
            if rule_path.endswith("*"):
                if path.startswith(rule_path[:-1]):
                    return True
            elif path == rule_path or path.startswith(rule_path):
                return True
        return False

    def check_rate_limit(self) -> PolicyDecision:
        if self.policy is None:
            return PolicyDecision(True, "no policy")
        limit = int(self.policy.limits.get("max_requests_per_minute") or 0)
        if limit <= 0:
            return PolicyDecision(True, "rate limit disabled")
        now = time.monotonic()
        while self._request_times and now - self._request_times[0] > 60:
            self._request_times.popleft()
        if len(self._request_times) >= limit:
            return PolicyDecision(False, f"rate limit exceeded ({limit}/min)")
        self._request_times.append(now)
        return PolicyDecision(True, "within rate limit")

    def evaluate_tool(self, tool: str, arguments: dict[str, Any] | None) -> PolicyDecision:
        args = arguments or {}
        action_class = tool_action_class(tool)
        decision = PolicyDecision(True, action_class=action_class, tool=tool)

        if self.policy is None:
            decision.reason = "no policy loaded — permissive"
            return decision

        actions = self.policy.actions
        if action_class == "passive" and not actions.get("passive", True):
            return PolicyDecision(False, "passive tools disabled by policy", action_class, tool=tool)
        if action_class == "replay" and not actions.get("replay", True):
            return PolicyDecision(False, "replay tools disabled by policy", action_class, tool=tool)
        if action_class == "active_scan" and not actions.get("active_scan", False):
            return PolicyDecision(False, "active scan disabled by policy", action_class, tool=tool)

        rate = self.check_rate_limit()
        if not rate.allowed:
            return PolicyDecision(False, rate.reason, action_class, tool=tool)

        host = extract_host_from_tool_args(tool, args)
        if action_class in ("replay", "active_scan") or host:
            host_decision = self.check_host(host)
            if not host_decision.allowed:
                host_decision.action_class = action_class
                host_decision.tool = tool
                return host_decision

        content = args.get("content") or args.get("request") or args.get("httpRequest")
        if isinstance(content, str):
            parsed = parse_http_request_line(content)
            if parsed:
                method, path = parsed
                if method in MUTATING_METHODS and not actions.get("mutate", True):
                    return PolicyDecision(
                        False,
                        f"mutate blocked by policy ({method} {path}); "
                        "set actions.mutate: true in policy.yml to allow writes",
                        action_class,
                        host=host,
                        tool=tool,
                    )
                if self.is_destructive_http(method, path):
                    if not actions.get("destructive", False) and not self.destructive_unlocked():
                        return PolicyDecision(
                            False,
                            f"destructive request blocked ({method} {path}); "
                            f"set {self.policy.destructive_require_env}=1 to unlock",
                            action_class,
                            host=host,
                            tool=tool,
                        )

        decision.host = host
        decision.reason = "allowed"
        return decision

    def audit(self, tool: str, arguments: dict[str, Any] | None, decision: PolicyDecision, elapsed_ms: float) -> None:
        if self.policy is None:
            return
        record = {
            "ts": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "project": self.policy.project,
            "tool": tool,
            "host": decision.host,
            "action_class": decision.action_class,
            "allowed": decision.allowed,
            "reason": decision.reason,
            "elapsed_ms": round(elapsed_ms, 1),
        }
        day = datetime.now(timezone.utc).strftime("%Y-%m-%d")
        audit_file = self.policy.audit_dir() / f"{day}.jsonl"
        with audit_file.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(record, separators=(",", ":")) + "\n")

    def truncate_response(self, text: str) -> str:
        if self.policy is None:
            return text
        limit = int(self.policy.limits.get("max_response_bytes") or 0)
        if limit <= 0 or len(text.encode("utf-8")) <= limit:
            return text
        return text[:limit] + f"\n… [truncated at {limit} bytes by policy]"


def resolve_policy_path() -> Path | None:
    """Locate policy.yml: BURP_POLICY_PATH, else cwd under projects/<name>/."""
    explicit = os.environ.get("BURP_POLICY_PATH") or os.environ.get("BURP_PROJECT_MANIFEST")
    if explicit:
        path = Path(explicit).expanduser().resolve()
        return path if path.is_file() else None

    cwd = Path.cwd().resolve()
    parts = cwd.parts
    if "projects" in parts:
        idx = parts.index("projects")
        if idx + 1 < len(parts):
            name = parts[idx + 1]
            candidate = REPO_ROOT / "projects" / name / "config" / "policy.yml"
            if candidate.is_file():
                return candidate

    return None


def resolve_project_root() -> Path | None:
    path = resolve_policy_path()
    if path is not None:
        return path.parent.parent
    return None


def check_host_for_project(host: str, project_root: Path | str) -> PolicyDecision:
    policy_path = Path(project_root) / "config" / "policy.yml"
    if not policy_path.is_file():
        return PolicyDecision(True, "no policy file")
    engine = PolicyEngine(ProjectPolicy.from_file(policy_path))
    return engine.check_host(host)


def destructive_allowed(project_root: Path | str) -> bool:
    policy_path = Path(project_root) / "config" / "policy.yml"
    if not policy_path.is_file():
        return False
    policy = ProjectPolicy.from_file(policy_path)
    if not policy.actions.get("mutate", True):
        return False
    if policy.actions.get("destructive"):
        return True
    env_name = policy.destructive_require_env
    return bool(os.environ.get(env_name, "").strip())


def mutate_allowed(project_root: Path | str) -> bool:
    policy_path = Path(project_root) / "config" / "policy.yml"
    if not policy_path.is_file():
        return True
    policy = ProjectPolicy.from_file(policy_path)
    return bool(policy.actions.get("mutate", True))


def check_http_for_project(method: str, path: str, project_root: Path | str) -> PolicyDecision:
    policy_path = Path(project_root) / "config" / "policy.yml"
    if not policy_path.is_file():
        return PolicyDecision(True, "no policy file")
    engine = PolicyEngine(ProjectPolicy.from_file(policy_path))
    method = method.upper()
    path = path.split("?", 1)[0]
    actions = engine.policy.actions
    if method in MUTATING_METHODS and not actions.get("mutate", True):
        return PolicyDecision(
            False,
            f"mutate blocked by policy ({method} {path})",
        )
    if engine.is_destructive_http(method, path):
        if not actions.get("destructive", False) and not engine.destructive_unlocked():
            return PolicyDecision(
                False,
                f"destructive request blocked ({method} {path})",
            )
    return PolicyDecision(True, "allowed")
