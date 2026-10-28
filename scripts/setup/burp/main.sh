#!/usr/bin/env bash
# CLI entry for Windows Burp home wiring (sourced modules under this dir).
set -euo pipefail

BURP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$BURP_DIR/common.sh"
# shellcheck source=home.sh
source "$BURP_DIR/home.sh"
# shellcheck source=jar.sh
source "$BURP_DIR/jar.sh"
# shellcheck source=java.sh
source "$BURP_DIR/java.sh"
# shellcheck source=verify.sh
source "$BURP_DIR/verify.sh"
# shellcheck source=loader.sh
source "$BURP_DIR/loader.sh"
# shellcheck source=write.sh
source "$BURP_DIR/write.sh"
# shellcheck source=install.sh
source "$BURP_DIR/install.sh"

usage() {
  cat <<'EOF'
burp/main.sh — configure a local Windows Burp Suite install (runners + shortcut)

Usage:
  ./scripts/setup/burp/main.sh [options]

Default action (no --check / --fetch-jar): copy staged jar if needed, confirm,
write runners, verify. If staging/home have no jar, downloads the latest
Desktop JAR from PortSwigger first.

Burp home (first match wins):
  1. --burp-home PATH
  2. BURP_HOME from config/local.env or environment
  3. %USERPROFILE%\BurpSuite  (via WSL → /mnt/c/Users/<you>/BurpSuite)
  4. ~/BurpSuite              (native macOS / Linux)

Collision guard: if the default home equals the repo dir (repo cloned to
~/BurpSuite), runtime files go to <default>/$BURP_HOME_SUBDIR (default app/)
instead of polluting the repo. -y auto-picks that; interactive asks. The
chosen path is persisted to config/local.env as BURP_HOME. Explicit
--burp-home / BURP_HOME is always respected (warned if it lands in the repo).

Jar: PortSwigger Desktop download (product=desktop&type=Jar) → staging → home.
  --fetch-jar downloads into scripts/setup/platforms/staging/burp/ (gitignored).
  Install copies staging → home when home has no jar, or with --force (upgrades
  to latest; keeps existing home jar if download fails).
  Older staged jars are offered for removal [y/N] (default N); or:
  ./scripts/clean.sh --include-staging  (keeps newest staged jar only).
  Manual drop of burpsuite_*.jar into staging or Burp home still works.
One staged jar = auto-pick; several = prompt (or newest with -y).

Options:
  --burp-home PATH    Windows or WSL path to Burp home
  --fetch-jar         Download latest Desktop jar from PortSwigger into staging only
  --check, --verify   Verify only (no writes)
  --force             Overwrite bat/vbs/shortcut/loader; upgrade home jar to
                      latest Desktop JAR (fetch if needed); prune older home jars;
                      with --fetch-jar, re-download even if staging has a jar
  --skip-shortcut     Do not create/update the desktop .lnk
  --name NAME         Shortcut display name (default: Burp Suite Professional)
  -y, --yes           Non-interactive (skip confirm; auto-pick newest staged jar)
  -h, --help          This help

Writes (under Burp home) from scripts/setup/platforms/{windows,unix}/ templates:
  burpsuite.bat              java -jar burploader.jar (KeygenForm; reads .burp.config.ini)
  burpsuite-hidden.vbs       runs .bat with hidden console
  burploader.jar             built from platforms/windows/loader/
  .burp.config.ini           auto_run=0, ignore=0 (KeygenForm prefs)
  icon.ico                   from windows/icon.ico

Also sets BURP_HOME in config/local.env (Windows path with forward slashes).

Collision guard (repo at the default ~/BurpSuite): `-y` auto-installs runtime
files under `$BURP_HOME_SUBDIR` (default `app/`) and persists that as BURP_HOME;
without `-y` it prompts. Set `BURP_HOME_SUBDIR` first if you want another name.

Examples:
  ./scripts/setup/burp/main.sh --fetch-jar -y
  ./scripts/setup/burp/main.sh --fetch-jar --force -y
  ./scripts/setup/burp/main.sh --check
  ./scripts/setup/burp/main.sh --burp-home 'C:/Users/me/BurpSuite' -y
  ./scripts/setup/burp/main.sh --force -y   # rewire + upgrade jar to latest

Launchers it writes (per platform):
  macOS/Linux  Burp home/burpsuite.sh  — background run + process manager:
                 ./burpsuite.sh [run|--gui|status|stop|restart|logs]
               Desktop app entry also added (~/.local/share/applications/BurpSuite.desktop,
                 silent launch via --gui; errors pop a dialog).
  Windows      Burp home/burpsuite.bat  — start | status | stop (+ hidden-vbs shortcut)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    --burp-home)
      shift
      [[ $# -gt 0 ]] || { burp_err "--burp-home needs a path"; exit 1; }
      CLI_BURP_HOME=$1
      ;;
    --fetch-jar) DO_FETCH_JAR=1 ;;
    --check|--verify) DO_CHECK=1 ;;
    --force) FORCE=1 ;;
    --skip-shortcut) SKIP_SHORTCUT=1 ;;
    --name)
      shift
      [[ $# -gt 0 ]] || { burp_err "--name needs a value"; exit 1; }
      SHORTCUT_NAME=$1
      ;;
    -y|--yes) ASSUME_YES=1 ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
  shift
done

burp_load_local_env

if [[ "$DO_CHECK" -eq 1 && "$DO_FETCH_JAR" -eq 1 ]]; then
  burp_err "Use either --check or --fetch-jar, not both"
  exit 1
fi

if [[ "$DO_CHECK" -eq 1 ]]; then
  do_verify
  exit $?
fi

if [[ "$DO_FETCH_JAR" -eq 1 ]]; then
  fetch_staged_jar
  exit $?
fi

do_install
exit $?
