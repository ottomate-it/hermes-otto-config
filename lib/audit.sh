#!/usr/bin/env bash
# lib/audit.sh — read-only security inventory and pre-change backups.
# shellcheck shell=bash

_audit_snapshot() {  # _audit_snapshot FILENAME command [args...]
  local name="$1"
  shift
  if [ "$DRY_RUN" = "1" ]; then
    printf '%s[dry ]%s save %s output to %s/snapshot/%s\n' \
      "$OTTO_A" "$OTTO_X" "$*" "$BACKUP_DIR" "$name"
    return 0
  fi
  "$@" > "$BACKUP_DIR/snapshot/$name" 2>&1 || true
}

_audit_sshd_settings() {
  local file="$1" line
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|\#*) continue ;;
    esac
    if grep -qiE '^(Include|PasswordAuthentication|PermitRootLogin|KbdInteractiveAuthentication)[[:space:]]' <<< "$line"; then
      printf '  %s: %s\n' "$file" "$line"
    fi
  done < "$file"
}

audit_system() {
  step "Security audit (read-only)"
  local ssh_dir=/etc/ssh/sshd_config.d
  local files=() confs=() jail_files=() existing=()
  local hermes_home="${OTTO_HERMES_HOME:-/opt/hermes/.hermes}"
  local hermes_user="${OTTO_HERMES_USER:-hermes}" user_home="" line="" sockets="" exposed=0

  [ -f /etc/ssh/sshd_config ] && files+=(/etc/ssh/sshd_config)
  if [ -d "$ssh_dir" ]; then
    while IFS= read -r -d '' line; do confs+=("$line"); done \
      < <(find "$ssh_dir" -maxdepth 1 -type f -print0 2>/dev/null)
    if [ "${#confs[@]}" -gt 0 ]; then files+=("${confs[@]}"); fi
  fi
  for line in /etc/ufw /etc/firewalld /etc/fail2ban /etc/sysctl.d; do
    [ -e "$line" ] && files+=("$line")
  done
  for line in /etc/default/ufw /etc/sysctl.conf \
    /etc/apt/apt.conf.d/20auto-upgrades /etc/dnf/automatic.conf; do
    [ -e "$line" ] && files+=("$line")
  done
  backup_init
  if [ "${#files[@]}" -gt 0 ]; then
    if [ "$DRY_RUN" = 1 ]; then
      printf '%s[dry ]%s back up with backup_path: %s\n' "$OTTO_A" "$OTTO_X" "${files[*]}"
    else
      backup_paths "${files[@]}"
    fi
  fi
  ensure_dir "$BACKUP_DIR/snapshot" 700 root:root
  [ "$DRY_RUN" = 1 ] || write_rollback_note

  info "OpenSSH configuration (uncommented Include and authentication settings):"
  if [ -f /etc/ssh/sshd_config ]; then
    _audit_sshd_settings /etc/ssh/sshd_config
    existing+=("OpenSSH server configuration")
  else
    info "  /etc/ssh/sshd_config is not present."
  fi
  if [ "${#confs[@]}" -gt 0 ]; then
    for line in "${confs[@]}"; do _audit_sshd_settings "$line"; done
  else
    info "  No files currently exist in $ssh_dir."
  fi

  info "Firewall state:"
  if command_exists ufw && service_active ufw; then
    ufw status verbose 2>&1 || true
    existing+=("active ufw firewall")
  else
    info "  ufw is not active."
  fi
  if command_exists firewall-cmd && service_active firewalld; then
    firewall-cmd --state 2>&1 || true
    firewall-cmd --list-all 2>&1 || true
    _audit_snapshot firewalld-list-all.txt firewall-cmd --list-all
    existing+=("active firewalld firewall")
  else
    info "  firewalld is not active."
  fi
  if command_exists nft; then
    nft list ruleset 2>&1 || true
    _audit_snapshot nft-ruleset.txt nft list ruleset
  fi
  if command_exists iptables; then
    iptables -S 2>&1 || true
    _audit_snapshot iptables-rules.txt iptables -S
  fi

  info "fail2ban state:"
  if pkg_is_installed fail2ban; then
    info "  Package: installed; service active: $(service_active fail2ban && printf yes || printf no); enabled: $(service_enabled fail2ban && printf yes || printf no)"
    existing+=("fail2ban package")
  else
    info "  Package is not installed."
  fi
  if [ -d /etc/fail2ban/jail.d ]; then
    while IFS= read -r -d '' line; do jail_files+=("$line"); done \
      < <(find /etc/fail2ban/jail.d -maxdepth 1 -type f -print0 2>/dev/null)
  fi
  for line in /etc/fail2ban/jail.conf /etc/fail2ban/jail.local; do
    [ -f "$line" ] && jail_files+=("$line")
  done
  if [ "${#jail_files[@]}" -gt 0 ]; then
    for line in "${jail_files[@]}"; do info "  Jail file: $line"; done
  fi

  info "Automatic updates:"
  if [ "${DISTRO_FAMILY:-}" = debian ]; then
    if pkg_is_installed unattended-upgrades; then
      info "  unattended-upgrades installed; service active: $(service_active unattended-upgrades && printf yes || printf no)"
      existing+=("unattended-upgrades")
    else
      info "  unattended-upgrades is not installed."
    fi
  elif [ "${DISTRO_FAMILY:-}" = rhel ]; then
    if pkg_is_installed dnf-automatic; then
      info "  dnf-automatic installed; timer active: $(service_active dnf-automatic.timer && printf yes || printf no)"
      existing+=("dnf-automatic")
    else
      info "  dnf-automatic is not installed."
    fi
  fi

  if command_exists docker; then
    info "Docker is installed; querying published containers:"
    if docker ps --format '{{.Names}} {{.Ports}}' > /dev/null 2>&1; then
      docker ps --format '{{.Names}} {{.Ports}}' 2>&1 || true
      _audit_snapshot docker-ps.txt docker ps --format '{{.Names}} {{.Ports}}'
      existing+=("Docker with a responding daemon")
    else
      info "  Docker daemon did not answer; no container snapshot collected."
      existing+=("Docker CLI (daemon unavailable)")
    fi
  else
    info "Docker is not installed."
  fi

  info "Listening TCP/UDP sockets:"
  if command_exists ss; then
    sockets="$(ss -tulpn 2>&1 || true)"
    printf '%s\n' "$sockets"
    _audit_snapshot listening-sockets.txt ss -tulpn
    while IFS= read -r line; do
      case "$line" in
        *:9120\ *|*:8642\ *)
          case "$line" in
            *127.0.0.1:9120\ *|*127.0.0.1:8642\ *|*\[::1\]:9120\ *|*\[::1\]:8642\ *|*::1:9120\ *|*::1:8642\ *) ;;
            *) warn "EXPOSED SERVICE: port 9120 or 8642 is bound beyond loopback: $line"; exposed=1 ;;
          esac
          ;;
      esac
    done <<< "$sockets"
    [ "$exposed" -eq 0 ] && info "  No non-loopback binding on ports 9120 or 8642 was detected."
  else
    warn "ss is unavailable; listening sockets could not be audited."
  fi

  info "Existing Hermes installation:"
  if command_exists hermes; then
    info "  CLI: $(command -v hermes)"
    existing+=("Hermes CLI")
  else
    info "  Hermes CLI not found on PATH."
  fi
  [ -e /opt/hermes ] && { info "  Found /opt/hermes"; existing+=("/opt/hermes"); }
  [ -e /root/.hermes ] && { info "  Found /root/.hermes"; existing+=("root Hermes state"); }
  if [ -n "$hermes_user" ] && [ "$hermes_user" != root ]; then
    user_home="$(getent passwd "$hermes_user" 2>/dev/null | cut -d: -f6 || true)"
    [ -n "$user_home" ] && [ -e "$user_home/.hermes" ] && {
      info "  Found $user_home/.hermes"; existing+=("$hermes_user Hermes state");
    }
  fi
  [ -e "$hermes_home" ] && { info "  Found configured Hermes home: $hermes_home"; existing+=("configured Hermes home"); }

  step "Audit summary"
  if [ "${#existing[@]}" -gt 0 ]; then
    info "Already present: $(printf '%s; ' "${existing[@]}" | sed 's/; $//')."
  else
    info "No existing SSH server, firewall, fail2ban, automatic-update, Docker, or Hermes installation was detected."
  fi
  if [ "${#files[@]}" -gt 0 ]; then
    info "All existing configuration files found in the audit will be preserved in the backup before any later changes."
  fi
  info "Existing users, SSH keys, firewall rules, Docker containers, and Hermes data will be preserved."
  if [ "$DRY_RUN" = 1 ]; then
    ok "Audit dry run complete. Backups and command snapshots would be written to $BACKUP_DIR."
  else
    ok "Audit complete. Original files and available command snapshots are in $BACKUP_DIR."
  fi
}
