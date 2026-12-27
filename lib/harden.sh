#!/usr/bin/env bash
# lib/harden.sh — reversible SSH, kernel, fail2ban, and firewall hardening.
# shellcheck shell=bash

_otto_restore_sshd() {
  local path backup
  for path in /etc/ssh/sshd_config.d/00-otto-hardening.conf /etc/ssh/sshd_config; do
    backup="${BACKUP_DIR}/files${path}"
    if [ -f "$backup" ]; then
      run cp -a "$backup" "$path"
    elif [ "$path" = /etc/ssh/sshd_config.d/00-otto-hardening.conf ] && [ -e "$path" ]; then
      # The hardening file is new, so restoring its absent pre-run state means removal.
      run rm -f "$path"
    fi
  done
}

_otto_sshd_config_files() {
  local file
  printf '%s\n' /etc/ssh/sshd_config
  if [ -d /etc/ssh/sshd_config.d ]; then
    while IFS= read -r -d '' file; do printf '%s\n' "$file"; done \
      < <(find /etc/ssh/sshd_config.d -maxdepth 1 -type f -name '*.conf' -print0 2>/dev/null | sort -z)
  fi
}

_otto_print_sshd_conflicts() {
  local -a files=()
  local file
  while IFS= read -r file; do files+=("$file"); done < <(_otto_sshd_config_files)
  grep -nEi '^[[:space:]]*(Include|PubkeyAuthentication|PermitEmptyPasswords|MaxAuthTries|LoginGraceTime|X11Forwarding|PermitRootLogin|PasswordAuthentication|KbdInteractiveAuthentication)([[:space:]]+|$)' \
    "${files[@]}" 2>/dev/null || true
}

_otto_ssh_port() {
  local file port=""
  while IFS= read -r file && [ -z "$port" ]; do
    [ -f "$file" ] || continue
    port="$(awk 'tolower($1) == "port" && $1 !~ /^#/ { print $2; exit }' "$file")"
  done < <(_otto_sshd_config_files)
  port="${port:-22}"
  case "$port" in
    *[!0-9]*|'') die "Invalid SSH Port '$port' in sshd configuration; correct it before configuring the firewall." ;;
  esac
  [ "$port" -ge 1 ] && [ "$port" -le 65535 ] || die "SSH Port '$port' is outside 1-65535; correct it before configuring the firewall."
  printf '%s' "$port"
}

_otto_web_server_present() {
  local binary package
  for binary in nginx apache2 apachectl httpd caddy; do
    command_exists "$binary" && return 0
  done
  for package in nginx apache2 httpd caddy; do
    pkg_is_installed "$package" && return 0
  done
  return 1
}

_otto_sshd_jail_enabled() {
  local -a files=()
  local file
  for file in /etc/fail2ban/jail.conf /etc/fail2ban/jail.local; do
    [ -f "$file" ] && files+=("$file")
  done
  if [ -d /etc/fail2ban/jail.d ]; then
    while IFS= read -r -d '' file; do files+=("$file"); done \
      < <(find /etc/fail2ban/jail.d -maxdepth 1 -type f -print0 2>/dev/null)
  fi
  [ "${#files[@]}" -gt 0 ] || return 1
  awk '
    /^[[:space:]]*\[/ {
      in_sshd = ($0 ~ /^[[:space:]]*\[sshd\][[:space:]]*$/)
      next
    }
    in_sshd {
      setting = tolower($0)
      if (setting ~ /^[[:space:]]*enabled[[:space:]]*=[[:space:]]*(true|yes|1)([[:space:]]|;|$)/) found = 1
    }
    END { exit(found ? 0 : 1) }
  ' "${files[@]}"
}

_otto_harden_ssh() {
  step "SSH hardening"
  local include='Include /etc/ssh/sshd_config.d/*.conf'
  local dropin=/etc/ssh/sshd_config.d/00-otto-hardening.conf
  local admin="${OTTO_ADMIN_USER:-}" account=root account_home=/root account_group=root
  local key="${OTTO_SSH_KEY:-}" key_file="${OTTO_SSH_KEY_FILE:-}"
  local auth_keys valid_keys=0 password_auth permit_root effective

  [ -f /etc/ssh/sshd_config ] || die "/etc/ssh/sshd_config is missing; install and configure openssh-server before hardening SSH."
  ensure_dir /etc/ssh/sshd_config.d 755 root:root
  if ! grep -qxF "$include" /etc/ssh/sshd_config; then
    append_once /etc/ssh/sshd_config "$include"
    info "Added the sshd_config.d Include; 00-otto-hardening.conf sorts before 50-cloud-init.conf."
  else
    info "sshd_config already includes sshd_config.d/*.conf."
  fi

  if [ -n "$admin" ]; then
    account="$admin"
    if ! id "$account" >/dev/null 2>&1; then
      run useradd --create-home --shell /bin/bash "$account"
      ok "Created admin user $account."
    else
      info "Admin user already exists: $account"
    fi
    if [ "${DISTRO_FAMILY:-}" = debian ]; then
      run usermod -aG sudo "$account"
    elif [ "${DISTRO_FAMILY:-}" = rhel ]; then
      run usermod -aG wheel "$account"
    else
      die "Cannot choose an administrative group for distro family '${DISTRO_FAMILY:-unset}'."
    fi
    warn "Set a sudo password for $account with: passwd $account"
    account_home="$(getent passwd "$account" 2>/dev/null | cut -d: -f6 || true)"
    account_group="$(id -gn "$account" 2>/dev/null || true)"
    if [ "$DRY_RUN" = 1 ]; then
      account_home="${account_home:-/home/$account}"
      account_group="${account_group:-$account}"
    fi
    [ -n "$account_home" ] || die "Cannot determine the home directory for $account."
    [ -n "$account_group" ] || die "Cannot determine the primary group for $account."
  else
    account_home="$(getent passwd root 2>/dev/null | cut -d: -f6 || true)"
    account_home="${account_home:-/root}"
  fi

  if [ -z "$key" ] && [ -n "$key_file" ]; then
    [ -r "$key_file" ] || die "SSH public-key file is not readable: $key_file"
    key="$(cat "$key_file")"
  fi
  auth_keys="$account_home/.ssh/authorized_keys"
  ensure_dir "$account_home/.ssh" 700 "$account:$account_group"
  if [ -n "$key" ]; then
    valid_public_key "$key" || die "The supplied SSH public key is invalid. Provide a complete OpenSSH public key (for example, ssh-ed25519 ...)."
    append_once "$auth_keys" "$key"
    run chown "$account:$account_group" "$auth_keys"
    run chmod 600 "$auth_keys"
    ok "Authorized the supplied SSH key for $account (duplicates are skipped)."
  else
    info "No new SSH key supplied; existing keys in $auth_keys will be checked."
  fi
  valid_keys="$(count_valid_keys "$auth_keys")"
  info "Valid authorized SSH keys for $account: $valid_keys"

  if [ "$valid_keys" -ge 1 ]; then
    password_auth=no
    permit_root=prohibit-password
    [ -n "$admin" ] && permit_root=no
  else
    password_auth=yes
    permit_root=yes
    warn "No valid SSH key is installed for $account; password and root login remain enabled to prevent lockout."
  fi

  write_file_atomic "$dropin" \
    '# Managed by Hermes Otto Config. The 00- prefix precedes 50-cloud-init.conf.' \
    '# OpenSSH uses first-match-wins for most singleton options.' \
    'PubkeyAuthentication yes' \
    'PermitEmptyPasswords no' \
    'MaxAuthTries 4' \
    'LoginGraceTime 30' \
    'X11Forwarding no' \
    "PermitRootLogin $permit_root" \
    "PasswordAuthentication $password_auth" \
    "KbdInteractiveAuthentication $password_auth"

  if ! run sshd_test; then
    _otto_restore_sshd
    die "sshd rejected the hardened configuration. Restored the backup; inspect $(sshd_binary) -t output and conflicting Include files before rerunning."
  fi
  run reload_ssh
  if [ "$DRY_RUN" = 1 ]; then
    ok "SSH hardening planned; syntax and effective-value checks deferred in dry-run mode."
    return 0
  fi

  effective="$(sshd_effective)"
  if ! grep -qx "passwordauthentication $password_auth" <<< "$effective" || \
     ! grep -qx "permitrootlogin $permit_root" <<< "$effective" || \
     ! grep -qx "kbdinteractiveauthentication $password_auth" <<< "$effective"; then
    warn "Effective sshd values did not match the requested hardening. Effective values:"
    grep -Ei '^(passwordauthentication|permitrootlogin|kbdinteractiveauthentication) ' <<< "$effective" || true
    warn "Potentially conflicting configuration lines:"
    _otto_print_sshd_conflicts
    _otto_restore_sshd
    reload_ssh
    die "SSH effective configuration was wrong; backups restored. Move the Include before conflicting directives or remove conflicting earlier settings, then rerun."
  fi
  ok "sshd syntax, reload, and effective authentication settings verified."
}

_otto_harden_sysctl() {
  step "Conservative kernel/network hardening"
  write_file_atomic /etc/sysctl.d/90-otto-hardening.conf \
    '# Managed by Hermes Otto Config: conservative host baseline.' \
    'net.ipv4.conf.all.accept_source_route = 0' \
    'net.ipv4.conf.default.accept_source_route = 0' \
    'net.ipv4.conf.all.accept_redirects = 0' \
    'net.ipv4.conf.default.accept_redirects = 0' \
    'net.ipv4.conf.all.secure_redirects = 0' \
    'net.ipv4.conf.default.secure_redirects = 0' \
    'net.ipv4.conf.all.send_redirects = 0' \
    'net.ipv4.conf.default.send_redirects = 0' \
    'net.ipv4.icmp_echo_ignore_broadcasts = 1' \
    'net.ipv4.icmp_ignore_bogus_error_responses = 1' \
    'net.ipv4.tcp_syncookies = 1' \
    'fs.protected_hardlinks = 1' \
    'fs.protected_symlinks = 1' \
    'fs.protected_fifos = 2' \
    'fs.protected_regular = 2' \
    'kernel.dmesg_restrict = 1' \
    'kernel.kptr_restrict = 2' \
    'kernel.randomize_va_space = 2' \
    'kernel.yama.ptrace_scope = 1' \
    '# rp_filter is deliberately unchanged: strict filtering can break Docker and asymmetric routing.'
  run sysctl --system
  ok "Applied /etc/sysctl.d/90-otto-hardening.conf."
}

_otto_harden_fail2ban() {
  step "fail2ban SSH jail"
  if _otto_sshd_jail_enabled; then
    info "An enabled sshd jail already exists; leaving its configuration unchanged."
  else
    ensure_dir /etc/fail2ban/jail.d 755 root:root
    write_file_atomic /etc/fail2ban/jail.d/otto-sshd.local \
      '[sshd]' \
      'enabled = true' \
      'backend = systemd' \
      'maxretry = 5' \
      'bantime = 10m'
    ok "Installed the otto-sshd fail2ban jail."
  fi
  run systemctl enable --now fail2ban
}

_otto_harden_firewall() {
  step "Firewall hardening"
  local backend ssh_port web_server=no file
  backend="$(firewall_backend)"
  ssh_port="$(_otto_ssh_port)"
  _otto_web_server_present && web_server=yes

  case "$backend" in
    ufw)
      if [ "${IPV6_PRESENT:-0}" = 1 ]; then
        file=/etc/default/ufw
        if [ -f "$file" ] && grep -qx 'IPV6=yes' "$file"; then
          info "ufw IPv6 support is already enabled."
        elif [ -f "$file" ] && grep -qE '^[[:space:]]*IPV6=' "$file"; then
          backup_path "$file"
          run sed -i -E 's/^[[:space:]]*IPV6=.*/IPV6=yes/' "$file"
        elif [ -f "$file" ]; then
          append_once "$file" 'IPV6=yes'
        else
          write_file_atomic "$file" 'IPV6=yes'
        fi
      fi
      run ufw default deny incoming
      run ufw default allow outgoing
      run ufw allow "$ssh_port/tcp" comment 'OpenSSH'
      if [ "$web_server" = yes ]; then
        run ufw allow 80/tcp comment 'HTTP'
        run ufw allow 443/tcp comment 'HTTPS'
      else
        info "No web server detected; not opening ports 80 or 443."
      fi
      info "Ports 9120 and 8642 are intentionally not opened; they must remain loopback-only."
      run ufw --force enable
      ;;
    firewalld)
      run systemctl enable --now firewalld
      run firewall-cmd --permanent --add-service=ssh
      [ "$ssh_port" = 22 ] || run firewall-cmd --permanent --add-port="$ssh_port/tcp"
      if [ "$web_server" = yes ]; then
        run firewall-cmd --permanent --add-service=http
        run firewall-cmd --permanent --add-service=https
      else
        info "No web server detected; not adding http or https services."
      fi
      info "Ports 9120 and 8642 are intentionally not opened; they must remain loopback-only."
      run firewall-cmd --reload
      ;;
    *) die "Unsupported firewall backend '$backend'. Install/configure ufw or firewalld, then rerun." ;;
  esac
  warn "Docker published container ports bypass ufw/firewalld. Bind containers to 127.0.0.1 (for example, -p 127.0.0.1:9120:9120). Docker's FORWARD policy is left unchanged."
  ok "Firewall configured through $backend; SSH port $ssh_port allowed."
}

_otto_harden_system_impl() {
  _otto_harden_ssh
  _otto_harden_sysctl
  _otto_harden_fail2ban
  _otto_harden_firewall
  enable_auto_updates
}

harden_system() {
  if [ "$DRY_RUN" = 1 ]; then
    # common.sh's backup_path writes MANIFEST.txt even in dry-run mode. Override
    # only in this subshell so every write helper remains side-effect free.
    (
      backup_path() {
        [ -e "$1" ] || return 0
        printf '%s[dry ]%s back up %s\n' "$OTTO_A" "$OTTO_X" "$1"
      }
      _otto_harden_system_impl
    )
  else
    _otto_harden_system_impl
  fi
}
