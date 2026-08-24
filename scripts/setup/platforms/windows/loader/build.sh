#!/usr/bin/env bash
# Rebuild dist/burploader.jar from src/
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/src"
DIST="$ROOT/dist"
CLASSES="$DIST/classes"
JAR="$DIST/burploader.jar"
MANIFEST="$ROOT/META-INF/MANIFEST.MF"
SOURCES_LIST="$DIST/sources.list"

EXPORTS=(
  --add-exports java.base/jdk.internal.org.objectweb.asm=ALL-UNNAMED
  --add-exports java.base/jdk.internal.org.objectweb.asm.tree=ALL-UNNAMED
)

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: '$1' not found" >&2
    echo "Install OpenJDK 21 in WSL (recommended):" >&2
    echo "  sudo apt update && sudo apt install -y openjdk-21-jdk" >&2
    echo "Windows Temurin 21 (for running Burp):" >&2
    echo "  https://adoptium.net/temurin/releases?version=21&os=any&arch=any" >&2
    exit 1
  }
}

need javac
need jar

# Soft check: warn if javac is outside 17–21 (build may still fail on 25+)
_javac_line="$(javac -version 2>&1 | head -n1 || true)"
_maj=""
if [[ "$_javac_line" =~ javac[[:space:]]+1\.([0-9]+) ]]; then
  _maj="${BASH_REMATCH[1]}"
elif [[ "$_javac_line" =~ javac[[:space:]]+([0-9]+) ]]; then
  _maj="${BASH_REMATCH[1]}"
fi
if [[ -n "$_maj" ]] && { [[ "$_maj" -lt 17 ]] || [[ "$_maj" -gt 21 ]]; }; then
  echo "warning: javac major $_maj — burploader expects JDK 17–21 (JDK 25+ removed internal ASM)" >&2
  echo "  sudo apt install -y openjdk-21-jdk" >&2
fi
unset _javac_line _maj

[[ -f "$MANIFEST" ]] || {
  echo "error: missing $MANIFEST" >&2
  exit 1
}

rm -rf "$DIST"
mkdir -p "$CLASSES"

mapfile -t JAVA_FILES < <(find "$SRC" -type f -name '*.java' | sort)
[[ ${#JAVA_FILES[@]} -gt 0 ]] || {
  echo "error: no .java under $SRC" >&2
  exit 1
}

printf '%s\n' "${JAVA_FILES[@]}" >"$SOURCES_LIST"

echo "Compiling ${#JAVA_FILES[@]} sources → $CLASSES"
javac "${EXPORTS[@]}" -encoding UTF-8 -d "$CLASSES" @"$SOURCES_LIST"
rm -f "$SOURCES_LIST"

echo "Packaging $JAR"
jar cfm "$JAR" "$MANIFEST" -C "$CLASSES" .

echo "OK: $JAR"
jar tf "$JAR" | head -20
