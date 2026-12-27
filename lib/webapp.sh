#!/usr/bin/env bash
# lib/webapp.sh — loopback Webapp listener, Nous OAuth registration and app pairing.
# Sourced by otto.sh after lib/common.sh, lib/distro.sh and lib/hermes.sh.
# shellcheck shell=bash

_webapp_binary() {
  if declare -F _hermes_binary >/dev/null 2>&1; then
    _hermes_binary
    return
  fi
  local home candidate
  home="$(dirname -- "${OTTO_HERMES_HOME:-/opt/hermes/.hermes}")"
  for candidate in "$home/.local/bin/hermes" /opt/hermes/.local/bin/hermes; do
    if [ -x "$candidate" ]; then printf '%s' "$candidate"; return 0; fi
  done
  return 1
}

_webapp_require_binary() {
  local bin
  if [ "$DRY_RUN" = "1" ]; then
    bin="$(dirname -- "${OTTO_HERMES_HOME:-/opt/hermes/.hermes}")/.local/bin/hermes"
  else
    bin="$(_webapp_binary)" \
      || die "Hermes is not installed for $OTTO_HERMES_USER. Run the hermes module before webapp setup."
  fi
  printf '%s' "$bin"
}

_webapp_nous_auth() {
  local bin="$1" auth_list="" nous_found=0
  step "Nous Portal OAuth"

  if [ "$DRY_RUN" != "1" ]; then
    auth_list="$(run_as "$OTTO_HERMES_USER" "$bin" auth list 2>/dev/null || true)"
    if grep -qi 'nous' <<< "$auth_list"; then nous_found=1; fi
  fi

  if [ "$nous_found" = "1" ]; then
    ok "A Nous credential is already present — skipping OAuth."
    return 0
  fi
  if [ "${ASSUME_YES:-0}" = "1" ]; then
    info "Non-interactive mode: skipping 'hermes auth add nous'."
    info "Before pairing an app, run: sudo -H -u $OTTO_HERMES_USER $bin auth add nous"
    return 0
  fi
  if ! otto_confirm "Sign in to the Nous Portal now (interactive OAuth)?" "n"; then
    info "OAuth skipped. Pairing requires: sudo -H -u $OTTO_HERMES_USER $bin auth add nous"
    return 0
  fi
  if ! run_as "$OTTO_HERMES_USER" "$bin" auth add nous; then
    warn "Nous OAuth was not completed. Retry: sudo -H -u $OTTO_HERMES_USER $bin auth add nous"
  else
    ok "Nous Portal OAuth completed."
  fi
}

_webapp_mobile_connector() {
  local bin="$1" plugins="" found=0
  step "Mobile push connector plugin"

  if [ "$DRY_RUN" != "1" ]; then
    plugins="$(run_as "$OTTO_HERMES_USER" "$bin" plugins list 2>/dev/null || true)"
    if grep -q 'hermes-mobile-app-connector' <<< "$plugins"; then found=1; fi
  fi
  if [ "$found" = "1" ]; then
    info "hermes-mobile-app-connector is already listed."
  fi

  info "Ensuring hermes-mobile-app-connector is installed and enabled."
  if [ "$found" != "1" ]; then
    if ! run_as "$OTTO_HERMES_USER" "$bin" plugins install hermes-mobile-app-connector; then
      warn "Mobile connector is unavailable or could not be installed. App pairing still works;"
      warn "push notifications require: $bin plugins install hermes-mobile-app-connector"
      return 0
    fi
  fi
  # A listed plugin may still be disabled, so always run enable (idempotent).
  if ! run_as "$OTTO_HERMES_USER" "$bin" plugins enable hermes-mobile-app-connector; then
    warn "Connector present but could not be enabled (possibly listed as disabled). Check '$bin plugins list' and enable it manually."
    return 0
  fi
  ok "hermes-mobile-app-connector installed and enabled."
}

_webapp_print_manual_steps() {
  cat <<EOF

Remote access — remaining manual steps
======================================
Public URL: $OTTO_PUBLIC_URL
Webapp listener: http://127.0.0.1:9120 (loopback only; never expose port 9120)

Cloudflare Tunnel (named tunnel only):
  1. Create/select a NAMED tunnel and add a published application:
       Public hostname: ${OTTO_PUBLIC_URL#https://}
       Service:         http://127.0.0.1:9120
  2. Route the hostname's DNS to that named tunnel and start/cloudflared enable it.
  3. Do NOT put Cloudflare Access in front of this hostname: it breaks the app's
     Nous OAuth sign-in gate.
  4. Do NOT use trycloudflare/quick tunnels: rotating URLs break OAuth callbacks.

Tailscale Serve alternative:
  tailscale serve --bg 9120
  Use the resulting HTTPS Tailnet URL. NEVER use 'tailscale funnel'.

Hermes Mobile pairing:
  1. Connect to a Self-Hosted Server → Direct.
  2. Enter $OTTO_PUBLIC_URL (the https URL with NO port).
  3. Sign in with your Nous account and pick agents.
  4. Settings → Notifications → Set up notifications → Send Test.

Hermes Desktop pairing:
  Settings → Machines → Add connection → Remote machine URL + Sign in,
  or add the server over SSH (user@host with an SSH key).

Verification:
  sudo -H -u $OTTO_HERMES_USER hermes webapp --status
  Expected listener: Serving at http://127.0.0.1:9120

The separate OpenAI-compatible API listener on port 8642 remains disabled.
EOF
}

hermes_remote_access() {
  : "${OTTO_HERMES_USER:=hermes}"
  : "${OTTO_HERMES_HOME:=/opt/hermes/.hermes}"
  : "${OTTO_PUBLIC_URL:=}"

  if [ -z "$OTTO_PUBLIC_URL" ]; then
    info "Webapp remote access is not configured (no --public-url); nothing changed."
    cat <<'EOF'
Enable it later with:
  sudo bash otto.sh --only webapp --public-url https://hermes.example.com
Then front the loopback listener (http://127.0.0.1:9120) with a named
Cloudflare Tunnel, or use 'tailscale serve --bg 9120' (never funnel).
Do not expose port 9120 publicly, use quick tunnels, or add Cloudflare Access.
EOF
    return 0
  fi
  case "$OTTO_PUBLIC_URL" in
    https://*) : ;;
    *) die "--public-url must be an HTTPS URL (for example https://hermes.example.com); got: $OTTO_PUBLIC_URL" ;;
  esac

  local bin restart_needed=0
  bin="$(_webapp_require_binary)"

  # OAuth first: public-URL registration needs a Nous credential.
  _webapp_nous_auth "$bin"

  step "Register Webapp public URL"
  if ! run_as "$OTTO_HERMES_USER" "$bin" webapp register --public-url "$OTTO_PUBLIC_URL"; then
    warn "Webapp registration failed (outbound HTTPS and a reachable Nous Portal are required)."
    warn "Continuing with local setup; retry later: $bin webapp register --public-url $OTTO_PUBLIC_URL"
  else
    ok "Registered public URL: $OTTO_PUBLIC_URL"
  fi

  step "Configure Webapp listener on 127.0.0.1:9120"
  if ! run_as "$OTTO_HERMES_USER" "$bin" webapp --host 127.0.0.1 --port 9120 --no-open; then
    die "Could not configure/start the Webapp. Check: sudo -H -u $OTTO_HERMES_USER $bin webapp --status"
  fi

  _webapp_mobile_connector "$bin"
  restart_needed=1

  step "Restart gateway and show Webapp status"
  if [ "$restart_needed" = "1" ]; then
    # System-scope restart must run as root, never via run_as (service user has no sudo).
    if ! run sudo env HERMES_HOME="$OTTO_HERMES_HOME" "$bin" gateway restart --system; then
      warn "System-scope restart failed. Try: sudo $bin gateway restart --system"
    fi
  fi
  if ! run_as "$OTTO_HERMES_USER" "$bin" webapp --status; then
    warn "Could not read Webapp status. Expected: Serving at http://127.0.0.1:9120"
  fi

  _webapp_print_manual_steps
}
