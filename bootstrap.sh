#!/usr/bin/env bash
# bootstrap.sh — curl-able entry point for Hermes Otto Config.
#   curl -fsSL https://raw.githubusercontent.com/ottomate-it/hermes-otto-config/main/bootstrap.sh | sudo bash
# Optional: pass any otto.sh flags through, e.g. ... | sudo bash -s -- --dry-run
set -euo pipefail

REPO_URL="${OTTO_REPO_URL:-https://github.com/ottomate-it/hermes-otto-config.git}"
BRANCH="${OTTO_BRANCH:-main}"
DEST="${OTTO_DEST:-/opt/hermes-otto-config}"

# --dry-run must not mutate anything, not even git installation or the clone.
for _arg in "$@"; do
  case "$_arg" in -n|--dry-run) OTTO_BOOTSTRAP_DRY_RUN=1 ;; esac
done
if [ "${OTTO_BOOTSTRAP_DRY_RUN:-0}" = "1" ]; then
  cat <<EOF
[dry] bootstrap.sh would:
  1. Install git if missing (apt-get or dnf).
  2. Clone $REPO_URL (branch $BRANCH) into $DEST (or fetch+reset if present).
  3. Run: bash $DEST/otto.sh $*
No changes were made.
EOF
  exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root: curl -fsSL .../bootstrap.sh | sudo bash" >&2
  exit 1
fi

if ! command -v git >/dev/null 2>&1; then
  echo "Installing git first..."
  if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq && apt-get install -y -qq git
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y -q git
  else
    echo "No supported package manager found; install git manually." >&2
    exit 1
  fi
fi

if [ -d "$DEST/.git" ]; then
  git -C "$DEST" fetch --depth 1 origin "$BRANCH"
  git -C "$DEST" reset --hard "origin/$BRANCH"
else
  rm -rf "$DEST"
  git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$DEST"
fi

exec bash "$DEST/otto.sh" "$@"
