#!/usr/bin/env bash
# lib/common.sh — shared helpers for Hermes Otto Config.
# Sourced by otto.sh and every lib/*.sh module. No external dependencies beyond bash + coreutils.
# shellcheck shell=bash

: "${OTTO_VERSION:=0.1.0}"
: "${DRY_RUN:=0}"
: "${ASSUME_YES:=0}"
: "${NO_COLOR:=0}"

# --- retro-terminal-green palette (matches ottomateit.com simple_site) ---------
_otto_palette() {
  if [ "$NO_COLOR" = "1" ] || [ ! -t 1 ]; then
    OTTO_G="" OTTO_D="" OTTO_A="" OTTO_R="" OTTO_W="" OTTO_X=""
  else
    OTTO_G=$'\033[38;2;0;255;65m'    # #00ff41 phosphor green
    OTTO_D=$'\033[38;2;0;122;32m'    # #007a20 dim green
    OTTO_A=$'\033[38;2;255;176;0m'   # #ffb000 amber
    OTTO_R=$'\033[38;2;255;51;85m'   # #ff3355 red
    OTTO_W=$'\033[38;2;245;245;245m' # #f5f5f5 text
    OTTO_X=$'\033[0m'
  fi
}
_otto_palette

otto_banner() {
  [ "${OTTO_NO_BANNER:-0}" = "1" ] && return 0
  local asset="${OTTO_ROOT:-.}/assets/banner.txt"
  if [ -f "$asset" ]; then
    printf '%s' "$OTTO_G"
    cat "$asset"
    printf '%s' "$OTTO_X"
  fi
  printf '%sHermes Otto Config%s — hardened Hermes Agent on your own Linux box (v%s)\n' "$OTTO_D" "$OTTO_X" "$OTTO_VERSION"
  printf '%sDefault deny. Explicit allow. Reversible.%s\n\n' "$OTTO_D" "$OTTO_X"
}

# --- logging ------------------------------------------------------------------
log()   { printf '%s[%s]%s %s\n' "$OTTO_D" "$(date +%H:%M:%S)" "$OTTO_X" "$*"; }
step()  { printf '\n%s┌─ %s%s\n%s└────────────────────────────────────────────────────────%s\n' "$OTTO_G" "$*" "$OTTO_X" "$OTTO_D" "$OTTO_X"; }
ok()    { printf '%s[ ok ]%s %s\n' "$OTTO_G" "$OTTO_X" "$*"; }
info()  { printf '%s[info]%s %s\n' "$OTTO_D" "$OTTO_X" "$*"; }
warn()  { printf '%s[warn]%s %s\n' "$OTTO_A" "$OTTO_X" "$*" >&2; }
die()   { printf '%s[fail]%s %s\n' "$OTTO_R" "$OTTO_X" "$*" >&2; exit 1; }
debug() { [ "${OTTO_DEBUG:-0}" = "1" ] && printf '%s[dbg ]%s %s\n' "$OTTO_D" "$OTTO_X" "$*" || true; }

# --- tiny command runner: echoes in dry-run mode -------------------------------
run() {
  if [ "$DRY_RUN" = "1" ]; then
    printf '%s[dry ]%s %s\n' "$OTTO_A" "$OTTO_X" "$*"
  else
    "$@"
  fi
}

command_exists() { command -v "$1" >/dev/null 2>&1; }
require_root()   { [ "$(id -u)" -eq 0 ] || die "Run as root (sudo bash $0 ...)."; }
is_root()        { [ "$(id -u)" -eq 0 ]; }
service_active() { systemctl is-active --quiet "$1" 2>/dev/null; }
service_enabled(){ systemctl is-enabled --quiet "$1" 2>/dev/null; }

# --- interactive prompts (also safe under --yes) -------------------------------
otto_confirm() {  # otto_confirm "Question?" [default y|n]
  local q="$1" def="${2:-n}" reply
  [ "$ASSUME_YES" = "1" ] && return 0
  if [ "$DRY_RUN" = "1" ]; then printf '%s[dry ]%s %s (auto: %s)\n' "$OTTO_A" "$OTTO_X" "$q" "$def"; [ "$def" = "y" ]; return; fi
  if [ ! -t 0 ]; then [ "$def" = "y" ]; return; fi
  local suffix="[y/N]"; [ "$def" = "y" ] && suffix="[Y/n]"
  printf '%s? %s %s %s' "$OTTO_G" "$q" "$suffix" "$OTTO_X"
  read -r reply
  reply="${reply:-$def}"
  case "$reply" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

otto_prompt() {  # otto_prompt VAR "Question" [default] — sets VAR; never echoes secrets
  local var="$1" q="$2" def="${3:-}" reply
  if [ -n "${!var:-}" ]; then return 0; fi
  if [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then
    printf -v "$var" '%s' "$def"
  else
    printf '%s? %s%s%s [%s] ' "$OTTO_G" "$q" "$OTTO_X" "" "$def"
    read -r reply
    printf -v "$var" '%s' "${reply:-$def}"
  fi
  # Empty answers are allowed (blank = skip); required values are enforced by callers.
  return 0
}

otto_prompt_secret() {  # same but read -s, not stored in shell history by us
  local var="$1" q="$2" reply
  if [ -n "${!var:-}" ] || [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then return 0; fi
  printf '%s? %s%s ' "$OTTO_A" "$q" "$OTTO_X"
  read -rs reply
  printf '\n'
  printf -v "$var" '%s' "$reply"
  [ -n "${!var}" ] || die "A value is required for: $q"
}

# --- backups / rollback --------------------------------------------------------
: "${OTTO_BACKUP_ROOT:=/root/otto-backups}"
BACKUP_DIR=""

backup_init() {
  [ -n "$BACKUP_DIR" ] && return 0
  BACKUP_DIR="$OTTO_BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)-$$"
  run mkdir -p "$BACKUP_DIR"
  run chmod 700 "$BACKUP_DIR"  # backups may contain secrets (.env, keys)
  ok "Backups: $BACKUP_DIR"
}

backup_path() {  # backup_path /etc/ufw/user.rules — preserves path, no-op if absent
  local src="$1" dst
  [ "$DRY_RUN" = "1" ] && { debug "dry-run: would back up $src"; return 0; }
  [ -e "$src" ] || return 0
  backup_init
  dst="$BACKUP_DIR/files$src"
  run mkdir -p "$(dirname "$dst")"
  run cp -a "$src" "$dst"
  printf '%s\n' "$src" >> "$BACKUP_DIR/MANIFEST.txt"
  debug "backed up $src"
}

backup_paths() { local p; for p in "$@"; do backup_path "$p"; done; }

write_rollback_note() {
  [ "$DRY_RUN" = "1" ] && return 0
  backup_init
  cat > "$BACKUP_DIR/ROLLBACK.txt" <<EOF
Hermes Otto Config ran $(date -u +%FT%TZ) on $(hostname).
Files it replaced are under: $BACKUP_DIR/files/
To restore one: cp -a $BACKUP_DIR/files/etc/... /etc/...
To restore SSH specifically: cp -a $BACKUP_DIR/files/etc/ssh/sshd_config /etc/ssh/sshd_config
  then: systemctl restart ssh.socket 2>/dev/null || systemctl reload ssh
EOF
}

# --- file helpers --------------------------------------------------------------
write_file_atomic() {  # write_file_atomic /path content...
  local path="$1"; shift
  backup_path "$path"
  if [ "$DRY_RUN" = "1" ]; then printf '%s[dry ]%s write %s (%s lines)\n' "$OTTO_A" "$OTTO_X" "$path" "$#"; return 0; fi
  local tmp
  tmp="$(mktemp)"
  printf '%s\n' "$@" > "$tmp"
  mkdir -p "$(dirname "$path")"
  if [ "$(id -u)" -eq 0 ] && install --version >/dev/null 2>&1; then
    install -m 644 -o root -g root "$tmp" "$path"
  else
    install -m 644 "$tmp" "$path"
  fi
  rm -f "$tmp"
}

append_once() {  # append_once FILE "line"
  local file="$1" line="$2"
  [ -f "$file" ] && grep -qxF "$line" "$file" && return 0
  backup_path "$file"
  [ "$DRY_RUN" = "1" ] && { printf '%s[dry ]%s append %s\n' "$OTTO_A" "$OTTO_X" "$line"; return 0; }
  printf '%s\n' "$line" >> "$file"
}

ensure_dir() {  # ensure_dir PATH MODE [OWNER[:GROUP]]
  local dir="$1" mode="$2" owner="${3:-root:root}"
  if [ "$DRY_RUN" = "1" ]; then printf '%s[dry ]%s mkdir %s (%s %s)\n' "$OTTO_A" "$OTTO_X" "$dir" "$mode" "$owner"; return 0; fi
  if [ "$(id -u)" -eq 0 ]; then
    install -d -m "$mode" -o "${owner%%:*}" -g "${owner##*:}" "$dir"
  else
    install -d -m "$mode" "$dir"
  fi
}

# --- SSH key validation (used by harden + hermes modules) ----------------------
valid_public_key() { printf '%s\n' "$1" | ssh-keygen -l -f - >/dev/null 2>&1; }

count_valid_keys() {  # count_valid_keys FILE — prints number of valid public keys
  local n=0 line
  [ -f "$1" ] || { printf '0'; return 0; }
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|\#*) continue ;; esac
    if printf '%s\n' "$line" | ssh-keygen -l -f - >/dev/null 2>&1; then n=$((n + 1)); fi
  done < "$1"
  printf '%s' "$n"
}

# --- OpenSSH helpers -----------------------------------------------------------
sshd_binary() { command -v sshd || printf '/usr/sbin/sshd'; }

sshd_test() {  # return 0 if sshd config is valid
  mkdir -p /run/sshd
  "$(sshd_binary)" -t
}

sshd_effective() {  # capture once; NEVER pipe sshd -T into grep -q (SIGPIPE + pipefail)
  mkdir -p /run/sshd
  "$(sshd_binary)" -T 2>/dev/null || true
}

reload_ssh() {  # Ubuntu ≥22.10 uses socket activation; Debian/RHEL use ssh.service/sshd.service
  if [ "$DRY_RUN" = "1" ]; then printf '%s[dry ]%s reload SSH (socket or service)\n' "$OTTO_A" "$OTTO_X"; return 0; fi
  if service_enabled ssh.socket || service_active ssh.socket; then
    systemctl daemon-reload
    systemctl restart ssh.socket
  elif systemctl reload ssh 2>/dev/null; then
    :
  elif systemctl reload sshd 2>/dev/null; then
    :
  else
    systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || service ssh reload 2>/dev/null || true
  fi
}

# --- misc ----------------------------------------------------------------------
run_as() {  # run_as USER command...  — preserves target HOME, never root's
  local user="$1"; shift
  if [ "$DRY_RUN" = "1" ]; then printf '%s[dry ]%s sudo -H -u %s %s\n' "$OTTO_A" "$OTTO_X" "$user" "$*"; return 0; fi
  sudo -H -u "$user" "$@"
}

append_allowed_path() {  # append_allowed_path PATH — grows EXTRA_READWRITE_PATHS, deduped
  local p="$1"
  case " ${EXTRA_READWRITE_PATHS:-} " in
    *" $p "*) : ;;
    *) EXTRA_READWRITE_PATHS="${EXTRA_READWRITE_PATHS:-} $p" ;;
  esac
  EXTRA_READWRITE_PATHS="${EXTRA_READWRITE_PATHS# }"
}
