# Scope

## In scope

- `https://example.com` (replace)

## Out of scope

- Third-party CDNs, auth providers you do not own, destructive DoS

## Rules of engagement

- No destructive actions unless explicitly approved (`BURP_ALLOW_DESTRUCTIVE=1` + policy)
- Prefer read/replay before mutate
