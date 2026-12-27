#!/usr/bin/env bash
# lib/deps.sh — required packages, installed idempotently per distribution.
# shellcheck shell=bash

install_dependencies() {
  step "Required system packages"
  local backend firewall_package required package
  local -a packages missing

  [ "${DISTRO_FAMILY:-}" = rhel ] && ensure_epel
  backend="$(firewall_backend)"
  case "$backend" in
    ufw|firewalld) firewall_package="$backend" ;;
    *) die "Unsupported firewall backend '$backend'; cannot select a firewall package." ;;
  esac

  packages=(ca-certificates curl git openssh-server fail2ban "$firewall_package" "${AUTOUPDATE_PKG:?Automatic-update package is not set}")
  missing=()
  for package in "${packages[@]}"; do
    if pkg_is_installed "$package"; then
      info "Already installed: $package"
    else
      missing+=("$package")
    fi
  done

  if [ "${#missing[@]}" -gt 0 ]; then
    info "Installing: ${missing[*]}"
    pkg_install "${missing[@]}"
  else
    ok "All required packages are already installed."
  fi

  if [ "$DRY_RUN" = 1 ]; then
    ok "Dependency installation planned (dry run; installation verification deferred)."
    return 0
  fi

  for package in "${packages[@]}"; do
    pkg_is_installed "$package" || die "Package '$package' failed to install. Inspect $PKG_MGR output, repair package sources, and rerun."
  done
  for required in curl git sshd fail2ban-server; do
    command_exists "$required" || die "Required command '$required' is unavailable after dependency installation. Check the corresponding package and PATH."
  done
  command_exists "$backend" || die "Firewall command '$backend' is unavailable after installing $firewall_package."
  case "${DISTRO_FAMILY:-}" in
    debian) command_exists unattended-upgrade || die "unattended-upgrades installed but unattended-upgrade is unavailable." ;;
    rhel) command_exists dnf-automatic || die "dnf-automatic installed but its command is unavailable." ;;
    *) die "Unsupported distribution family '${DISTRO_FAMILY:-unset}'." ;;
  esac
  ok "All required packages and commands verified."
}
