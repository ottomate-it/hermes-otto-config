#!/usr/bin/env bash
# lib/distro.sh — distro detection + package-manager abstraction.
# Supports: Debian ≥12, Ubuntu ≥22.04, RHEL/AlmaLinux/Rocky/Fedora (dnf) ≥9.
# shellcheck shell=bash

# detect_distro [OS_RELEASE_FILE]  (argument exists for tests)
detect_distro() {
  local os_release="${1:-/etc/os-release}"
  [ -r "$os_release" ] || die "Cannot read $os_release — unsupported system."

  # shellcheck disable=SC1090
  DISTRO_ID="" DISTRO_VERSION_ID="" DISTRO_ID_LIKE="" DISTRO_PRETTY=""
  DISTRO_ID="$(sed -n 's/^ID=//p' "$os_release" | tr -d '"')"
  DISTRO_VERSION_ID="$(sed -n 's/^VERSION_ID=//p' "$os_release" | tr -d '"')"
  DISTRO_ID_LIKE="$(sed -n 's/^ID_LIKE=//p' "$os_release" | tr -d '"')"
  DISTRO_PRETTY="$(sed -n 's/^PRETTY_NAME=//p' "$os_release" | tr -d '"')"

  DISTRO_FAMILY="" PKG_MGR="" PKG_INSTALL="" PKG_UPDATE="" PKG_QUERY=""
  AUTOUPDATE_PKG="" FIREWALL_PKG="" SSH_SERVICE=""

  case "$DISTRO_ID" in
    ubuntu|debian)
      DISTRO_FAMILY="debian"
      PKG_MGR="apt-get"
      PKG_UPDATE="apt-get update -qq"
      PKG_INSTALL="apt-get install -y -qq"
      PKG_QUERY="dpkg-query -W -f=\${Status}"
      AUTOUPDATE_PKG="unattended-upgrades"
      FIREWALL_PKG="ufw"
      SSH_SERVICE="ssh"
      ;;
    rhel|almalinux|rocky|rockylinux|centos|fedora)
      DISTRO_FAMILY="rhel"
      PKG_MGR="dnf"
      PKG_UPDATE="dnf -q makecache"
      PKG_INSTALL="dnf install -y -q"
      PKG_QUERY="rpm -q"
      AUTOUPDATE_PKG="dnf-automatic"
      FIREWALL_PKG="firewalld"
      SSH_SERVICE="sshd"
      ;;
    *)
      die "Unsupported distro '${DISTRO_ID:-unknown}'. Supported: Debian ≥12, Ubuntu ≥22.04, RHEL/AlmaLinux/Rocky/Fedora (dnf)."
      ;;
  esac

  # Version floor (major version only; Ubuntu uses 22.04 etc.)
  local major="${DISTRO_VERSION_ID%%.*}"
  case "$DISTRO_ID" in
    debian) [ "${major:-0}" -ge 12 ] || warn "Debian $DISTRO_VERSION_ID is older than the tested floor (12)." ;;
    ubuntu) [ "${major:-0}" -ge 22 ] || warn "Ubuntu $DISTRO_VERSION_ID is older than the tested floor (22.04)." ;;
    rhel|almalinux|rocky|rockylinux|centos) [ "${major:-0}" -ge 9 ] || warn "$DISTRO_ID $DISTRO_VERSION_ID is older than the tested floor (9)." ;;
    fedora) [ "${major:-0}" -ge 40 ] || warn "Fedora $DISTRO_VERSION_ID is older than the tested floor (40)." ;;
  esac

  # EPEL is needed on RHEL-family for fail2ban and some helpers.
  NEEDS_EPEL=0
  [ "$DISTRO_FAMILY" = "rhel" ] && [ "$DISTRO_ID" != "fedora" ] && NEEDS_EPEL=1

  # Honour IPv6 availability early (used by firewall module).
  IPV6_PRESENT=0
  [ -f /proc/net/if_inet6 ] && IPV6_PRESENT=1

  ok "Detected ${DISTRO_PRETTY:-$DISTRO_ID $DISTRO_VERSION_ID} — family=$DISTRO_FAMILY pkg=$PKG_MGR"
  # Distro facts are consumed by the sourced hardening/hermes modules.
  export DISTRO_ID DISTRO_VERSION_ID DISTRO_ID_LIKE DISTRO_PRETTY DISTRO_FAMILY
  export PKG_MGR PKG_INSTALL PKG_UPDATE PKG_QUERY AUTOUPDATE_PKG FIREWALL_PKG SSH_SERVICE NEEDS_EPEL IPV6_PRESENT
}

pkg_install() {  # pkg_install PKG [PKG...]
  [ "$#" -gt 0 ] || return 0
  export DEBIAN_FRONTEND=noninteractive
  # shellcheck disable=SC2086
  run $PKG_UPDATE
  # shellcheck disable=SC2086
  run $PKG_INSTALL "$@"
}

pkg_is_installed() {  # pkg_is_installed PKG
  if [ "$PKG_MGR" = "apt-get" ]; then
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
  else
    rpm -q "$1" >/dev/null 2>&1
  fi
}

ensure_epel() {
  [ "${NEEDS_EPEL:-0}" = "1" ] || return 0
  pkg_is_installed epel-release && return 0
  step "Enabling EPEL (Extra Packages for Enterprise Linux)"
  pkg_install epel-release
}

firewall_backend() {  # prints: ufw | firewalld | none
  if service_active firewalld; then printf 'firewalld'
  elif service_active ufw; then printf 'ufw'
  elif [ "$DISTRO_FAMILY" = "rhel" ]; then printf 'firewalld'
  else printf 'ufw'
  fi
}

# Default automatic-updates enablement, per family.
enable_auto_updates() {
  step "Automatic security updates"
  case "$DISTRO_FAMILY" in
    debian)
      pkg_install unattended-upgrades
      backup_path /etc/apt/apt.conf.d/20auto-upgrades
      write_file_atomic /etc/apt/apt.conf.d/20auto-upgrades \
        'APT::Periodic::Update-Package-Lists "1";' \
        'APT::Periodic::Unattended-Upgrade "1";'
      write_file_atomic /etc/apt/apt.conf.d/60unattended-upgrades-local \
        'Unattended-Upgrade::Automatic-Reboot "false";'
      run systemctl enable --now unattended-upgrades
      ;;
    rhel)
      pkg_install dnf-automatic
      backup_path /etc/dnf/automatic.conf
      # dnf-automatic uses an INI file; enable download+apply, never auto-reboot.
      if [ "$DRY_RUN" != "1" ]; then
        if [ -f /etc/dnf/automatic.conf ]; then
          sed -i 's/^apply_updates *= *.*/apply_updates = yes/' /etc/dnf/automatic.conf
          sed -i 's/^download_updates *= *.*/download_updates = yes/' /etc/dnf/automatic.conf
          grep -q '^apply_updates' /etc/dnf/automatic.conf || printf 'apply_updates = yes\n' >> /etc/dnf/automatic.conf
          grep -q '^download_updates' /etc/dnf/automatic.conf || printf 'download_updates = yes\n' >> /etc/dnf/automatic.conf
        fi
      else
        printf '%s[dry ]%s enable dnf-automatic timers\n' "$OTTO_A" "$OTTO_X"
      fi
      run systemctl enable --now dnf-automatic.timer
      ;;
  esac
}
