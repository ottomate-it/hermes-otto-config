# Changelog

All notable changes to Hermes Otto Config are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project intends to follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Fixed GitHub rendering of the README badges and tables: inline markdown
  badges and GitHub-flavored tables in the README and docs.
- Expanded the command-line reference with plain-language option descriptions,
  a module table (what each module does and why it matters), examples, and a
  newcomer glossary; `otto.sh --help` now summarizes the modules too.
- Rewrote "Why this exists" in a plainer, lighter voice, spelling out that the
  tool is a best-effort baseline (not comprehensive or production-ready).
- Replaced standalone "Otto" references with "Hermes Otto Config".
- Added colored text to the README that survives GitHub rendering: the shell
  examples are drawn as terminal-style code panels (pastel palette, light grey
  comments, colored commands, flags, paths, strings, variables and operators).
- Added an ASCII module pipeline and a terminal prompt line to the banner.

## [0.1.0] - 2026-12-26

### Added

- Interactive, flag-driven, configuration-file, non-interactive, and dry-run
  execution modes through `otto.sh` and the curl-able `bootstrap.sh` entry point.
- Distro detection and package abstractions for Debian 12+, Ubuntu 22.04+,
  RHEL/AlmaLinux/Rocky Linux 9+, and Fedora 40+.
- Security posture auditing for firewall, fail2ban, SSH, automatic updates,
  Docker, and listeners before configuration changes.
- Timestamped backups with preserved source paths, `MANIFEST.txt`, and
  `ROLLBACK.txt` under `/root/otto-backups/`.
- Lockout-aware SSH hardening, conservative sysctl settings, fail2ban,
  default-deny firewall rules, and automatic security updates.
- Hermes Agent installation as a dedicated non-admin systemd service with an
  explicit-allow sandbox and optional, narrowly scoped writable site roots.
- Webapp setup on `127.0.0.1:9120`, Nous Portal OAuth registration, named
  Cloudflare Tunnel and Tailscale Serve guidance, and mobile connector support.
- Existing Hermes backup import from directories, `.tar.gz`, `.tgz`, and `.zip`.
- Plain-Bash tests, distro fixtures, ShellCheck/syntax CI, and an
  eight-distribution container test matrix.
- Architecture, security, remote-access, testing, branding, contribution, and
  community documentation.

[0.1.0]: https://github.com/ottomate-it/hermes-otto-config/releases/tag/v0.1.0
