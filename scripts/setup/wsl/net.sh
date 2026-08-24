#!/usr/bin/env bash
# WSL networking helpers (sourced by scripts/setup/lib.sh).
# Safe to source on any platform — IO helpers no-op / return unknown off WSL.
# shellcheck shell=bash

# Raw default-gateway IP (WSL NAT host). Empty if unavailable / not useful off WSL.
burp_detect_gateway_ip() {
  if ! burp_is_wsl; then
    return 1
  fi
  ip route show default 2>/dev/null | awk '/default/ {print $3; exit}'
}

# Default-route interface name (e.g. eth0). Empty if unavailable.
burp_detect_wsl_iface() {
  if ! burp_is_wsl; then
    return 1
  fi
  ip route show default 2>/dev/null \
    | awk '/default/ {for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit }}'
}

# Convert host CIDR (e.g. 172.19.138.182/20) → network CIDR (172.19.128.0/20).
burp_ipv4_cidr_to_network() {
  local cidr=$1
  local prefix o1 o2 o3 o4 ip_int mask net
  [[ "$cidr" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)/([0-9]+)$ ]] || return 1
  o1="${BASH_REMATCH[1]}"; o2="${BASH_REMATCH[2]}"
  o3="${BASH_REMATCH[3]}"; o4="${BASH_REMATCH[4]}"
  prefix="${BASH_REMATCH[5]}"
  [[ "$prefix" -ge 0 && "$prefix" -le 32 ]] || return 1
  for o in "$o1" "$o2" "$o3" "$o4"; do
    [[ "$o" -ge 0 && "$o" -le 255 ]] || return 1
  done
  ip_int=$(( (o1 << 24) + (o2 << 16) + (o3 << 8) + o4 ))
  if [[ "$prefix" -eq 0 ]]; then
    mask=0
  else
    mask=$(( (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF ))
  fi
  net=$(( ip_int & mask ))
  printf '%d.%d.%d.%d/%d' \
    $(( (net >> 24) & 255 )) $(( (net >> 16) & 255 )) \
    $(( (net >> 8) & 255 )) $(( net & 255 )) "$prefix"
}

# Normalize Windows firewall address forms to network CIDR when possible.
# Accepts: 172.19.128.0/20  OR  172.19.128.0/255.255.240.0  OR plain IP.
burp_normalize_ipv4_network() {
  local raw=$1
  local ip m1 m2 m3 m4 mask_int prefix bit
  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"
  [[ -n "$raw" ]] || return 1
  if [[ "$raw" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)/([0-9]+)$ ]]; then
    burp_ipv4_cidr_to_network "$raw"
    return $?
  fi
  if [[ "$raw" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)/([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    ip="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.${BASH_REMATCH[3]}.${BASH_REMATCH[4]}"
    m1="${BASH_REMATCH[5]}"; m2="${BASH_REMATCH[6]}"
    m3="${BASH_REMATCH[7]}"; m4="${BASH_REMATCH[8]}"
    mask_int=$(( (m1 << 24) + (m2 << 16) + (m3 << 8) + m4 ))
    prefix=0
    for ((bit = 31; bit >= 0; bit--)); do
      if (( (mask_int >> bit) & 1 )); then
        prefix=$((prefix + 1))
      else
        break
      fi
    done
    burp_ipv4_cidr_to_network "${ip}/${prefix}"
    return $?
  fi
  if [[ "$raw" =~ ^([0-9]+)\.([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
    printf '%s' "$raw"
    return 0
  fi
  printf '%s' "$raw"
  return 0
}

# Current WSL NAT subnet as network CIDR. Empty / fail off WSL or if unknown.
burp_detect_wsl_subnet() {
  local iface cidr
  if ! burp_is_wsl; then
    return 1
  fi
  iface="$(burp_detect_wsl_iface || true)"
  [[ -n "$iface" ]] || return 1
  cidr="$(ip -4 -o addr show dev "$iface" 2>/dev/null | awk '{print $4; exit}')"
  [[ -n "$cidr" ]] || return 1
  burp_ipv4_cidr_to_network "$cidr"
}

# Path to the active Windows user's %USERPROFILE%\.wslconfig (via WSL mount).
burp_active_wslconfig_path() {
  local profile wsl_home
  if ! burp_is_wsl; then
    return 1
  fi
  profile="$(burp_win_userprofile 2>/dev/null || true)"
  [[ -n "$profile" ]] || return 1
  wsl_home="$(burp_win_to_wsl "$profile")"
  [[ -n "$wsl_home" ]] || return 1
  printf '%s/.wslconfig' "$wsl_home"
}

# Parse networkingMode from one .wslconfig file.
# Prints: mirrored | nat | conflict
# Returns 1 if unreadable / no networkingMode under [wsl2].
burp_parse_wslconfig_networking_mode() {
  local file=$1
  local line in_wsl2=0 section key value
  local -a found_values=()
  [[ -n "$file" && -f "$file" && -r "$file" ]] || return 1

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue

    if [[ "$line" =~ ^\[([^]]*)\]$ ]]; then
      section="${BASH_REMATCH[1]}"
      section="${section#"${section%%[![:space:]]*}"}"
      section="${section%"${section##*[![:space:]]}"}"
      if [[ "${section,,}" == "wsl2" ]]; then
        in_wsl2=1
      else
        in_wsl2=0
      fi
      continue
    fi

    [[ "$in_wsl2" -eq 1 ]] || continue
    [[ "$line" =~ ^([^=]+)=(.*)$ ]] || continue
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    key="${key#"${key%%[![:space:]]*}"}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ "$value" =~ ^([^#]*)# ]]; then
      value="${BASH_REMATCH[1]}"
      value="${value%"${value##*[![:space:]]}"}"
    fi
    if [[ "${key,,}" == "networkingmode" ]]; then
      found_values+=("${value,,}")
    fi
  done < "$file"

  if [[ "${#found_values[@]}" -eq 0 ]]; then
    return 1
  fi

  local first="${found_values[0]}" v
  for v in "${found_values[@]}"; do
    if [[ "$v" != "$first" ]]; then
      printf 'conflict'
      return 0
    fi
  done

  case "$first" in
    mirrored) printf 'mirrored' ;;
    *) printf 'nat' ;;
  esac
  return 0
}

# Active WSL networking mode: mirrored | nat | conflict | unknown
# Off WSL → unknown. Missing/unspecified networkingMode → nat (WSL default).
burp_wsl_networking_mode() {
  local cfg parsed
  if ! burp_is_wsl; then
    printf 'unknown'
    return 0
  fi
  if ! cfg="$(burp_active_wslconfig_path 2>/dev/null)"; then
    printf 'unknown'
    return 0
  fi
  if [[ ! -f "$cfg" ]]; then
    printf 'nat'
    return 0
  fi
  if ! parsed="$(burp_parse_wslconfig_networking_mode "$cfg")"; then
    printf 'nat'
    return 0
  fi
  if [[ "$parsed" == "conflict" ]]; then
    burp_warn "Conflicting networkingMode values in $cfg"
  fi
  printf '%s' "$parsed"
}

# True only when mode is unambiguously mirrored.
burp_wsl_mirrored() {
  [[ "$(burp_wsl_networking_mode 2>/dev/null || echo unknown)" == "mirrored" ]]
}
