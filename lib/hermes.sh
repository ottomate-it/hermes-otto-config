#!/usr/bin/env bash
# lib/hermes.sh — dedicated service user, Hermes install, system service + sandbox drop-in.
# Sourced by otto.sh after lib/common.sh and lib/distro.sh.
# shellcheck shell=bash

# --- internal helpers ----------------------------------------------------------

# Resolve the hermes binary for the service user. Prints path, returns 1 if absent.
_hermes_binary() {
  local home candidate
  home="$(_hermes_user_home)"
  for candidate in \
    "$home/.local/bin/hermes" \
    "/opt/hermes/.local/bin/hermes" \
    "/usr/local/bin/hermes" \
    "/usr/bin/hermes"; do
    if [ -x "$candidate" ]; then printf '%s' "$candidate"; return 0; fi
  done
  return 1
}

# Home directory of the service account = parent of OTTO_HERMES_HOME (default /opt/hermes).
_hermes_user_home() {
  local h
  h="$(dirname -- "${OTTO_HERMES_HOME%/}")"
  printf '%s' "${h:-/opt/hermes}"
}

# Primary group (normal accounts do not always get a same-named group on Debian).
_hermes_group() {
  if [ "$DRY_RUN" != "1" ] && id "$OTTO_HERMES_USER" >/dev/null 2>&1; then
    id -gn "$OTTO_HERMES_USER"
  else
    printf '%s' "$OTTO_HERMES_USER"
  fi
}

# Does the installed CLI support `gateway install --system`?
_hermes_supports_system_scope() {
  local bin="$1"
  [ "$DRY_RUN" = "1" ] && return 0
  # Capture all help output first; piping the producer into grep -q can SIGPIPE it
  # under pipefail and falsely select the fallback unit.
  local help_out
  help_out="$(run_as "$OTTO_HERMES_USER" "$bin" gateway install --help 2>/dev/null || true)"
  grep -qi -- '--system' <<< "$help_out"
}

# --- 1. service account --------------------------------------------------------

_hermes_ensure_user() {
  step "Hermes service account: $OTTO_HERMES_USER"
  local home
  home="$(_hermes_user_home)"

  if id "$OTTO_HERMES_USER" >/dev/null 2>&1; then
    ok "User '$OTTO_HERMES_USER' already exists — reusing."
  else
    info "Creating normal (non-system) account with home $home and shell /bin/bash."
    run useradd --user-group --create-home --home-dir "$home" --shell /bin/bash "$OTTO_HERMES_USER" \
      || die "useradd failed for '$OTTO_HERMES_USER'. Check that '$home' is creatable and the name is valid."
    ok "Created user '$OTTO_HERMES_USER'."
  fi

  # Enforce the non-admin invariant: a reused account must not already have sudo/wheel.
  if [ "$DRY_RUN" != "1" ]; then
    local groups
    groups="$(id -nG "$OTTO_HERMES_USER" 2>/dev/null || true)"
    case " $groups " in
      *" sudo "*|*" wheel "*)
        if [ "${OTTO_ALLOW_ADMIN_SERVICE_USER:-0}" = "1" ]; then
          warn "User '$OTTO_HERMES_USER' is in sudo/wheel ($groups) — allowed by OTTO_ALLOW_ADMIN_SERVICE_USER=1."
        else
          die "Account '$OTTO_HERMES_USER' belongs to sudo/wheel ($groups). Use a fresh non-admin account (--hermes-user hermes), remove it (gpasswd -d $OTTO_HERMES_USER sudo), or set OTTO_ALLOW_ADMIN_SERVICE_USER=1 to override."
        fi
        ;;
    esac
  fi

  if [ "${OTTO_DOCKER:-0}" = "1" ]; then
    warn "OTTO_DOCKER=1: adding '$OTTO_HERMES_USER' to the 'docker' group." \
         "The docker group is ROOT-EQUIVALENT — any container can mount / and own the host."
    run usermod -aG docker "$OTTO_HERMES_USER"
  fi
}

# --- 2. install Hermes as the service user -------------------------------------

_hermes_install_cli() {
  step "Hermes CLI installation"
  local bin
  if bin="$(_hermes_binary)"; then
    ok "Hermes already installed at $bin — skipping installer."
    return 0
  fi

  local installer
  if [ "$DRY_RUN" = "1" ]; then
    installer="${TMPDIR:-/tmp}/otto-hermes-install.dry-run.$$.sh"
  else
    installer="$(mktemp "${TMPDIR:-/tmp}/otto-hermes-install.XXXXXX.sh")" \
      || die "mktemp failed for the Hermes installer download."
  fi
  info "Downloading https://hermesagent.com/install.sh to $installer"
  if ! run curl -fsSL https://hermesagent.com/install.sh -o "$installer"; then
    run rm -f "$installer"
    die "Could not download the Hermes installer (outbound HTTPS required). Re-run when the network is up."
  fi
  # The root-owned temporary file must be readable by the unprivileged installer user.
  run chmod 0644 "$installer"

  if [ "$DRY_RUN" != "1" ]; then
    # Print the checksum so the run is auditable; never execute an unaudited pipe.
    if command_exists sha256sum; then
      info "install.sh sha256: $(sha256sum "$installer" | awk '{print $1}')"
    elif command_exists shasum; then
      info "install.sh sha256: $(shasum -a 256 "$installer" | awk '{print $1}')"
    else
      warn "No sha256sum/shasum available — cannot print the installer checksum."
    fi
  else
    info "Dry run: the installer SHA-256 is printed after download in a real run."
  fi

  if [ "${ASSUME_YES:-0}" != "1" ]; then
    if ! otto_confirm "Run the Hermes installer as user '$OTTO_HERMES_USER' now?" "y"; then
      run rm -f "$installer"
      die "Hermes installation declined. Re-run without --skip hermes when ready, or install manually as '$OTTO_HERMES_USER'."
    fi
  fi

  # run_as preserves the target user's HOME so the installer lands in ~hermes/.local.
  if ! run_as "$OTTO_HERMES_USER" bash "$installer"; then
    run rm -f "$installer"
    die "Hermes installer failed as '$OTTO_HERMES_USER'. Re-run manually: sudo -H -u $OTTO_HERMES_USER bash <install.sh>"
  fi
  run rm -f "$installer"

  if [ "$DRY_RUN" != "1" ]; then
    bin="$(_hermes_binary)" \
      || die "Installer finished but no hermes binary found under $(_hermes_user_home)/.local/bin. Inspect the installer output above."
    ok "Hermes installed: $bin"
  fi
}

# --- 3. HERMES_HOME permissions ------------------------------------------------

_hermes_secure_home() {
  local owner
  owner="$OTTO_HERMES_USER:$(_hermes_group)"
  step "HERMES_HOME permissions: $OTTO_HERMES_HOME"
  ensure_dir "$OTTO_HERMES_HOME" 700 "$owner"
  if [ -f "$OTTO_HERMES_HOME/.env" ]; then
    [ -L "$OTTO_HERMES_HOME/.env" ] && die ".env is a symlink ($OTTO_HERMES_HOME/.env); refusing — root chmod/chown would follow it outside HERMES_HOME."
    run chmod 600 "$OTTO_HERMES_HOME/.env"
    run chown "$owner" "$OTTO_HERMES_HOME/.env"
    ok ".env present — mode 600, owner $OTTO_HERMES_USER (contents never printed)."
  else
    info "No .env yet — put API keys in $OTTO_HERMES_HOME/.env (mode 600), never in unit files."
  fi
}

# --- 4. system service ---------------------------------------------------------

_hermes_write_unit_fallback() {  # _hermes_write_unit_fallback BINARY
  local bin="$1" home group
  home="$(_hermes_user_home)"
  group="$(_hermes_group)"
  info "Writing /etc/systemd/system/hermes-gateway.service directly (CLI lacks --system)."
  write_file_atomic /etc/systemd/system/hermes-gateway.service \
    "[Unit]" \
    "Description=Hermes Agent Gateway (installed by Hermes Otto Config)" \
    "After=network-online.target" \
    "Wants=network-online.target" \
    "" \
    "[Service]" \
    "Type=simple" \
    "User=$OTTO_HERMES_USER" \
    "Group=$group" \
    "ExecStart=$bin gateway run" \
    "WorkingDirectory=$home" \
    "Environment=HOME=$home" \
    "Environment=HERMES_HOME=$OTTO_HERMES_HOME" \
    "Environment=PATH=$home/.local/bin:/usr/local/bin:/usr/bin:/bin" \
    "Restart=always" \
    "RestartSec=5" \
    "" \
    "[Install]" \
    "WantedBy=multi-user.target"
  run systemctl daemon-reload
  run systemctl enable hermes-gateway.service
}

_hermes_install_service() {
  step "Hermes gateway system service"
  local bin
  if [ "$DRY_RUN" = "1" ]; then
    bin="$(_hermes_user_home)/.local/bin/hermes"
  else
    bin="$(_hermes_binary)" \
      || die "No hermes binary found — cannot install the service. Run the installer first."
  fi

  if _hermes_supports_system_scope "$bin"; then
    info "Using native system scope: hermes gateway install --system --run-as-user $OTTO_HERMES_USER"
    # Root invocation with explicit HERMES_HOME; back up any existing unit first.
    backup_path /etc/systemd/system/hermes-gateway.service
    if ! run sudo env HERMES_HOME="$OTTO_HERMES_HOME" "$bin" gateway install --system \
        --run-as-user "$OTTO_HERMES_USER"; then
      die "'hermes gateway install --system' failed. Try: sudo env HERMES_HOME=$OTTO_HERMES_HOME $bin gateway install --system --run-as-user $OTTO_HERMES_USER"
    fi
  else
    warn "This Hermes build does not support 'gateway install --system' — using Otto-written unit."
    _hermes_write_unit_fallback "$bin"
  fi

  if [ "$DRY_RUN" != "1" ] && [ ! -f /etc/systemd/system/hermes-gateway.service ]; then
    die "Expected /etc/systemd/system/hermes-gateway.service to exist after install. Check: $bin gateway install --help"
  fi
  ok "System unit installed: hermes-gateway.service"
}

# --- 5. sandbox drop-in --------------------------------------------------------

_hermes_write_sandbox() {
  step "Sandbox drop-in: 90-otto-hardening.conf"
  local home dropin_dir dropin
  home="$(_hermes_user_home)"
  dropin_dir="/etc/systemd/system/hermes-gateway.service.d"
  dropin="$dropin_dir/90-otto-hardening.conf"
  ensure_dir "$dropin_dir" 755 root:root

  # Explicit allow model: /opt/hermes + HERMES_HOME (if elsewhere) + caller extras.
  local -a rw_paths=() extra=()
  local p protect_home="true"
  append_allowed_path /opt/hermes
  case "$OTTO_HERMES_HOME" in
    /opt/hermes|/opt/hermes/*) : ;;
    *) append_allowed_path "$OTTO_HERMES_HOME" ;;
  esac
  case "$OTTO_HERMES_HOME" in
    /home/*|/root|/root/*|/run/user/*)
      protect_home="read-only"
      info "HERMES_HOME is under /home, /root or /run/user: ProtectHome=read-only (visible; writable only via ReadWritePaths)."
      ;;
  esac
  read -r -a extra <<< "${EXTRA_READWRITE_PATHS:-}"
  for p in "${extra[@]}"; do
    case "$p" in
      /*) : ;;
      *) die "--site-root must be an absolute path, got: $p" ;;
    esac
    [[ "$p" =~ ^[A-Za-z0-9_./-]+$ ]] || die "--site-root contains characters unsafe in a systemd unit (spaces, quotes or newlines): $p"
    case "$p" in *..*) die "--site-root must not contain '..': $p" ;; esac
    rw_paths+=("$p")
  done
  local rw_joined="${rw_paths[*]:-/opt/hermes}"

  info "ReadWritePaths allow-list: $rw_joined"
  write_file_atomic "$dropin" \
    "# Hermes Otto Config — sandbox for hermes-gateway.service." \
    "# Survives 'hermes gateway install' regeneration (drop-ins are merged, not replaced)." \
    "# Default deny, explicit allow: everything is read-only except ReadWritePaths below." \
    "" \
    "[Service]" \
    "NoNewPrivileges=true" \
    "PrivateTmp=true" \
    "ProtectSystem=strict" \
    "ProtectHome=$protect_home" \
    "ProtectKernelTunables=true" \
    "ProtectKernelModules=true" \
    "ProtectControlGroups=true" \
    "ProtectClock=true" \
    "RestrictSUIDSGID=true" \
    "LockPersonality=true" \
    "PrivateDevices=true" \
    "# AF_NETLINK is required by glibc DNS resolution and ip(8) tooling." \
    "RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6 AF_NETLINK" \
    "# Empty CapabilityBoundingSet = explicit allow model: no capabilities are granted." \
    "CapabilityBoundingSet=" \
    "ReadWritePaths=$rw_joined" \
    "" \
    "# Deliberately NOT set:" \
    "#   MemoryDenyWriteExecute — breaks JIT compilation used by Python/Node runtimes" \
    "#     and several Hermes dependencies (would crash the agent at startup)." \
    "#   RestrictNamespaces — the browser tool launches Chromium, which needs user" \
    "#     namespaces for its own sandbox; blocking them disables browser automation." \
    "# Add paths with: bash otto.sh --site-root /srv/www (repeatable)."
  run systemctl daemon-reload
}

_hermes_restart_and_verify() {
  step "Restart and verify hermes-gateway"
  run systemctl restart hermes-gateway.service
  if [ "$DRY_RUN" = "1" ]; then
    info "Dry run: skipping is-active verification."
    return 0
  fi
  if service_active hermes-gateway.service; then
    ok "hermes-gateway.service is active."
    info "Logs: journalctl -u hermes-gateway -f"
  else
    warn "hermes-gateway.service is NOT active — last 30 journal lines:"
    journalctl -u hermes-gateway.service -n 30 --no-pager >&2 || true
    die "Service failed to start. Fix the cause above, then: systemctl restart hermes-gateway"
  fi
}

# --- entry point ---------------------------------------------------------------

hermes_install() {
  : "${OTTO_HERMES_USER:=hermes}"
  : "${OTTO_HERMES_HOME:=/opt/hermes/.hermes}"
  : "${OTTO_DOCKER:=0}"

  _hermes_ensure_user
  _hermes_install_cli
  _hermes_secure_home
  _hermes_install_service
  _hermes_write_sandbox
  _hermes_restart_and_verify

  ok "Hermes module complete."
  info "Next: configure models with 'sudo -H -u $OTTO_HERMES_USER hermes setup'."
  info "Health check: 'sudo -H -u $OTTO_HERMES_USER hermes doctor'."
}
