#!/usr/bin/env bash
# otto.sh — Hermes Otto Config: harden a Linux box and run Hermes Agent as a hardened system service.
#
#   curl -fsSL https://raw.githubusercontent.com/ottomate-it/hermes-otto-config/main/bootstrap.sh | sudo bash
#   sudo bash otto.sh --dry-run
#   sudo bash otto.sh --public-url https://hermes.example.com --import-backup ./hermes-backup.tar.gz
#
# Design: idempotent modules, explicit allow-lists, backups before every write, dry-run first.
set -euo pipefail

OTTO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# When run via curl | bash, lib/ may not exist locally; bootstrap.sh clones the repo instead.
if [ ! -f "$OTTO_ROOT/lib/common.sh" ]; then
  printf 'lib/common.sh not found next to otto.sh — use bootstrap.sh (curl | bash) or run from the repo root.\n' >&2
  exit 1
fi

# shellcheck source=lib/common.sh
source "$OTTO_ROOT/lib/common.sh"
# shellcheck source=lib/distro.sh
source "$OTTO_ROOT/lib/distro.sh"

# ---- defaults (override with flags or --config) --------------------------------
OTTO_PUBLIC_URL=""
OTTO_IMPORT_BACKUP=""
OTTO_ADMIN_USER=""
OTTO_SSH_KEY=""
OTTO_SSH_KEY_FILE=""
OTTO_HERMES_USER="hermes"
OTTO_HERMES_HOME="/opt/hermes/.hermes"
OTTO_WEBAPP=1
OTTO_DOCKER=0
SKIP_MODULES=()
ONLY_MODULES=()
EXTRA_READWRITE_PATHS=""
OTTO_CONFIG_FILE=""

# These variables are the CLI-to-module interface; sourced modules read them.
export OTTO_PUBLIC_URL OTTO_IMPORT_BACKUP OTTO_ADMIN_USER OTTO_SSH_KEY OTTO_SSH_KEY_FILE
export OTTO_HERMES_USER OTTO_HERMES_HOME OTTO_WEBAPP OTTO_DOCKER EXTRA_READWRITE_PATHS OTTO_CONFIG_FILE

# Pre-scan for --config: config files load FIRST so explicit CLI flags always win.
# Config files are trusted shell code (they are sourced, not parsed as data).
for ((i = 1; i <= $#; i++)); do
  if [ "${!i}" = "--config" ]; then
    j=$((i + 1))
    OTTO_CONFIG_FILE="${!j:-}"
  fi
done
if [ -n "$OTTO_CONFIG_FILE" ]; then
  [ -r "$OTTO_CONFIG_FILE" ] || die "Cannot read config file: $OTTO_CONFIG_FILE"
  # shellcheck disable=SC1090
  source "$OTTO_CONFIG_FILE"
fi

usage() {
  cat <<EOF
Hermes Otto Config v${OTTO_VERSION}
Usage: sudo bash otto.sh [options]

Mode:
  -y, --yes                 Non-interactive; accept defaults (safe: password auth is
                            only disabled when a valid SSH key exists).
  -n, --dry-run             Print every action without changing anything.
      --config FILE         Read defaults from a shell-style config file.
      --only MODULE[,..]    Run only these modules (audit,deps,harden,hermes,webapp,import,verify).
      --skip MODULE[,..]    Skip modules.
      --no-banner           Suppress the ASCII banner.
      --debug               Verbose internal logging.
      --version             Print version and exit.

Choices:
      --public-url URL      HTTPS URL for the Webapp listener (e.g. https://hermes.example.com).
      --import-backup PATH  Restore an existing Hermes backup (dir, .tar.gz, .tgz or .zip).
      --admin-user NAME     Optional sudo user for SSH; root SSH login is then fully disabled.
      --ssh-key KEY         Authorize this public key (paste from your password manager).
      --ssh-key-file PATH   Read the public key from a file.
      --site-root PATH      Extra ReadWritePaths for the Hermes sandbox (repeatable).
      --hermes-user NAME    Service account name (default: hermes).
      --hermes-home DIR     Hermes state directory (default: /opt/hermes/.hermes).
      --no-webapp           Skip Webapp/tunnel setup (chat-gateway only).
      --docker              Allow Hermes to use Docker (adds it to the docker group;
                            warning: docker group is root-equivalent).

Modules (in order; choose with --only / --skip):
  audit    Read-only inventory; backs up SSH, firewall, fail2ban, sysctl and
           auto-update config before anything changes.
  deps     Installs curl, git, SSH server, fail2ban, firewall and automatic
           updates using apt-get or dnf (adds EPEL on RHEL-family hosts).
  harden   Applies the SSH, sysctl, fail2ban, firewall and auto-update baseline.
  hermes   Installs Hermes as a non-admin systemd service with a sandbox.
  webapp   Configures Webapp remote access (Nous OAuth, 127.0.0.1:9120, mobile
           connector) and prints tunnel and pairing steps.
  import   Restores a Hermes backup; runs only with --import-backup.
  verify   Shows effective settings, firewall and service status, backups,
           and rollback/log commands.

Hermes Otto Config backs up every file it changes under /root/otto-backups/<timestamp>/.
Set OTTO_ALLOW_ADMIN_SERVICE_USER=1 only if you insist on running the service as an
account that already has sudo/wheel (not recommended).
EOF
}

# ---- parse args ----------------------------------------------------------------
while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes|--non-interactive) ASSUME_YES=1; shift ;;
    -n|--dry-run) DRY_RUN=1; shift ;;
    --no-banner) OTTO_NO_BANNER=1; shift ;;
    --debug) OTTO_DEBUG=1; shift ;;
    --version) printf 'Hermes Otto Config v%s\n' "$OTTO_VERSION"; exit 0 ;;
    -h|--help) usage; exit 0 ;;
    --config) OTTO_CONFIG_FILE="${2:?Option --config requires a value}"; shift 2 ;;
    --public-url) OTTO_PUBLIC_URL="${2:?Option --public-url requires a value}"; shift 2 ;;
    --import-backup) OTTO_IMPORT_BACKUP="${2:?Option --import-backup requires a value}"; shift 2 ;;
    --admin-user) OTTO_ADMIN_USER="${2:?Option --admin-user requires a value}"; shift 2 ;;
    --ssh-key) OTTO_SSH_KEY="${2:?Option --ssh-key requires a value}"; shift 2 ;;
    --ssh-key-file) OTTO_SSH_KEY_FILE="${2:?Option --ssh-key-file requires a value}"; shift 2 ;;
    --site-root) EXTRA_READWRITE_PATHS="${EXTRA_READWRITE_PATHS} ${2:?Option --site-root requires a value}"; shift 2 ;;
    --hermes-user) OTTO_HERMES_USER="${2:?Option --hermes-user requires a value}"; shift 2 ;;
    --hermes-home) OTTO_HERMES_HOME="${2:?Option --hermes-home requires a value}"; shift 2 ;;
    --no-webapp) OTTO_WEBAPP=0; shift ;;
    --docker) OTTO_DOCKER=1; shift ;;
    --only) IFS=',' read -ra ONLY_MODULES <<< "${2:?Option --only requires a value}"; shift 2 ;;
    --skip) IFS=',' read -ra SKIP_MODULES <<< "${2:?Option --skip requires a value}"; shift 2 ;;
    *) die "Unknown argument: $1 (try --help)" ;;
  esac
done

EXTRA_READWRITE_PATHS="${EXTRA_READWRITE_PATHS# }"

module_enabled() {  # module_enabled hermes → 0 if selected
  local m="$1" x
  if [ "${#ONLY_MODULES[@]}" -gt 0 ]; then
    local found=1
    for x in "${ONLY_MODULES[@]}"; do [ "$x" = "$m" ] && found=0; done
    [ "$found" -eq 0 ] || return 1
  fi
  for x in "${SKIP_MODULES[@]}"; do [ "$x" = "$m" ] && return 1; done
  return 0
}

run_module() {  # run_module NAME function
  local name="$1" fn="$2"
  module_enabled "$name" || { info "Skipping module: $name"; return 0; }
  step "Module: $name"
  "$fn"
}

otto_verify() {
  step "Verification"
  if [ "$DRY_RUN" = "1" ]; then info "Dry run complete — no changes made."; return 0; fi
  info "sshd effective values:"
  sshd_effective | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|pubkeyauthentication) ' || true
  if command_exists ufw && service_active ufw; then ufw status | sed -n '1,12p'; fi
  if service_active firewalld; then firewall-cmd --state; firewall-cmd --list-all 2>/dev/null | sed -n '1,12p'; fi
  if systemctl list-unit-files hermes-gateway.service >/dev/null 2>&1 && [ -f /etc/systemd/system/hermes-gateway.service ]; then
    systemctl --no-pager --full status hermes-gateway 2>/dev/null | sed -n '1,6p' || true
  fi
  if command_exists docker; then
    warn "Reminder: 'docker -p' published ports bypass ufw/firewalld. Bind containers to 127.0.0.1."
  fi
  cat <<EOF

${OTTO_G}Done.${OTTO_X}
  Backups: ${BACKUP_DIR:-none created}
  Restore SSH:  cp -a ${BACKUP_DIR:-/root/otto-backups/<ts>}/files/etc/ssh/sshd_config /etc/ssh/sshd_config
                systemctl restart ssh.socket 2>/dev/null || systemctl reload ssh
  Hermes logs:  journalctl -u hermes-gateway -f
  Webapp:       ${OTTO_PUBLIC_URL:-not configured} (loopback 127.0.0.1:9120 behind your tunnel)
EOF
}

main() {
  otto_banner
  require_root
  detect_distro

  # Interactive wizard: only prompts for values not already supplied.
  if [ "$ASSUME_YES" != "1" ]; then
    info "Plan: audit → deps → harden → hermes → webapp → import → verify"
    if [ "$OTTO_WEBAPP" = "1" ] && [ -z "$OTTO_PUBLIC_URL" ]; then
      otto_prompt OTTO_PUBLIC_URL "Public HTTPS URL for the Webapp (blank to skip)" ""
    fi
    if [ -z "$OTTO_SSH_KEY" ] && [ -z "$OTTO_SSH_KEY_FILE" ]; then
      info "Password auth is only disabled when a valid public key is present."
      otto_prompt OTTO_SSH_KEY "Paste an SSH public key to authorize (blank to keep password auth)" ""
    fi
    otto_confirm "Continue with these settings?" "y" || die "Aborted by user."
  fi

  run_module audit   audit_system
  run_module deps    install_dependencies
  run_module harden  harden_system
  run_module hermes  hermes_install
  if [ "$OTTO_WEBAPP" = "1" ]; then
    run_module webapp hermes_remote_access
  fi
  if [ -n "$OTTO_IMPORT_BACKUP" ]; then
    run_module import otto_import_backup
  fi
  run_module verify  otto_verify
}

# Modules are optional until implemented; fail loudly if a requested module is missing.
load_module() {  # load_module file function
  local file="$OTTO_ROOT/lib/$1" fn="$2"
  if [ -f "$file" ]; then
    # shellcheck disable=SC1090
    source "$file"
  fi
  command -v "$fn" >/dev/null 2>&1 || die "Module function $fn not found (expected $file)."
}

load_module audit.sh   audit_system
load_module deps.sh    install_dependencies
load_module harden.sh  harden_system
load_module hermes.sh  hermes_install
load_module webapp.sh  hermes_remote_access
load_module backup.sh  otto_import_backup

main "$@"
