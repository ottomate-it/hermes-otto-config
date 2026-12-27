```text
   ____  ________________     __________  _   __________________
  / __ \/_  __/_  __/ __ \   / ____/ __ \/ | / / ____/  _/ ____/
 / / / / / /   / / / / / /  / /   / / / /  |/ / /_   / // / __  
/ /_/ / / /   / / / /_/ /  / /___/ /_/ / /|  / __/ _/ // /_/ /  
\____/ /_/   /_/  \____/   \____/\____/_/ |_/_/   /___/\____/  

+============================================================================+
|             DEFAULT DENY. EXPLICIT ALLOW. REVERSIBLE.                      |
+============================================================================+
```

# Hermes Otto Config

A distro-aware Bash bootstrapper that hardens a Linux server and installs Hermes
Agent as a sandboxed systemd service.

<a href="https://github.com/ottomate-it/hermes-otto-config/actions/workflows/ci.yml">
<img
alt="CI"
src="https://img.shields.io/github/actions/workflow/status/ottomate-it/hermes-otto-config/ci.yml?style=for-the-badge">
</a>
[![License: MIT](https://img.shields.io/badge/license-MIT-00ff41?style=for-the-badge)](LICENSE)
[![Bash >=4.4][badge-bash]](CONTRIBUTING.md#style-rules)
[![ShellCheck clean][badge-shellcheck]](.github/workflows/ci.yml)
[![Platforms][badge-platforms]](#distro-support)

## Why this exists

A useful agent needs persistent state, network access, and permission to do work.
A server exposed to the internet also needs a small attack surface. Hermes Otto
Config makes those requirements meet deliberately: inspect the host before
changing it, preserve what was there, allow only what the service needs, and make
every run repeatable.

It is an installer and hardening tool, not a hosted control plane. Your server,
credentials, backups, and remote-access relationship remain under your control.

## Features

The core requirements map directly to the implementation:

1. **Interactive or non-interactive.** Answer a short wizard, pass flags, or use
   `--yes` for unattended runs with the same SSH safety checks.
2. **Distro-aware.** Detect Debian and RHEL-family hosts and abstract package
   management, firewalls, SSH service names, and automatic updates.
3. **Dependency checks.** Install required host packages with `apt-get` or `dnf`,
   including EPEL where RHEL-family packages need it.
4. **Posture audit and backup.** Inspect firewall rules, fail2ban, SSH,
   automatic updates, Docker, and listeners before hardening. Back up files
   before replacing them.
5. **Conservative hardening.** Apply validated SSH settings, a restrained sysctl
   baseline, fail2ban, a default-deny firewall, and security updates.
6. **Explicit-allow Hermes sandbox.** Install Hermes Agent for a non-admin service
   account and layer a restrictive systemd drop-in over the generated unit.
7. **Import and restore.** Bring an existing Hermes state backup from a directory,
   `.tar.gz`, `.tgz`, or `.zip` into the selected Hermes home.
8. **Operational documentation.** Architecture, security, remote access, testing,
   contribution, and rollback guidance live in this repository.
9. **Operational extras.** Dry-run mode, module selection, repeatable site roots,
   idempotent writes, version/help output, and reversible configuration backups.

## Quick start

Run a dry run first. Read the proposed changes before allowing writes.

### From the published repository

```bash
curl -fsSL https://raw.githubusercontent.com/ottomate-it/hermes-otto-config/main/bootstrap.sh \
  | sudo bash -s -- --dry-run
```

Then run the same entry point without `--dry-run`:

```bash
curl -fsSL https://raw.githubusercontent.com/ottomate-it/hermes-otto-config/main/bootstrap.sh \
  | sudo bash
```

The bootstrapper clones into `/opt/hermes-otto-config` by default and executes
`otto.sh`. Piping a script to a privileged shell is a trust decision; clone and
inspect the source first if that better fits your operating practice.

### From a local checkout

```bash
sudo bash otto.sh --dry-run
sudo bash otto.sh
```

## Interactive and flag-driven use

With no `--yes`, Otto prompts only for values not already supplied. It asks for
the public Webapp URL and an optional SSH public key, shows the module plan, and
asks for confirmation. Leaving the key blank keeps password authentication
enabled; leaving the URL blank skips public Webapp configuration.

For repeatable provisioning, provide the choices as arguments:

```bash
sudo bash otto.sh --yes \
  --public-url https://hermes.example.com \
  --ssh-key-file /root/.ssh/authorized_keys \
  --site-root /var/www/example
```

A shell-style defaults file can be loaded with `--config`:

```bash
sudo bash otto.sh --config /root/otto-local.conf --dry-run
```

Keep local configuration and secrets out of version control. See
[docs/SECURITY.md](docs/SECURITY.md) before adding credentials to a host.

## Command-line reference

```text
sudo bash otto.sh [options]
```

+----------------------------+-----------------------------------------------+
| FLAG                       | PURPOSE                                       |
+----------------------------+-----------------------------------------------+
| -y, --yes                  | Accept defaults; skip confirmation prompts.   |
| -n, --dry-run              | Print actions without changing the host.      |
| --config FILE              | Source shell-style default values.            |
| --only MODULE[,..]         | Run only the named modules.                   |
| --skip MODULE[,..]         | Skip the named modules.                       |
| --public-url URL           | Set the public HTTPS Webapp URL.              |
| --import-backup PATH       | Import a directory or supported archive.      |
| --admin-user NAME          | Use a sudo user; disable root SSH login.      |
| --ssh-key KEY              | Authorize a validated SSH public key.         |
| --ssh-key-file PATH        | Read an SSH public key from a file.           |
| --site-root PATH           | Add a writable sandbox path; repeatable.      |
| --hermes-user NAME         | Set service account; default: hermes.         |
| --hermes-home DIR          | Default: /opt/hermes/.hermes.                 |
| --no-webapp                | Skip Webapp and tunnel setup.                 |
| --docker                   | Allow Docker access; root-equivalent.         |
| --no-banner                | Suppress the ASCII banner.                    |
| --debug                    | Enable verbose internal logging.              |
| --version                  | Print the version and exit.                   |
| -h, --help                 | Print command help and exit.                  |
+----------------------------+-----------------------------------------------+

Module names accepted by `--only` and `--skip` are `audit`, `deps`, `harden`,
`hermes`, `webapp`, `import`, and `verify`.

## Distro support

+----------------------------+---------+-----------+---------------------+------+
| DISTRIBUTION               | PACKAGE | FIREWALL  | AUTOMATIC UPDATES   | EPEL |
+----------------------------+---------+-----------+---------------------+------+
| Debian 12+                 | apt-get | ufw       | unattended-upgrades | No   |
| Ubuntu 22.04+              | apt-get | ufw       | unattended-upgrades | No   |
| RHEL 9+                    | dnf     | firewalld | dnf-automatic       | Yes  |
| AlmaLinux 9+               | dnf     | firewalld | dnf-automatic       | Yes  |
| Rocky Linux 9+             | dnf     | firewalld | dnf-automatic       | Yes  |
| Fedora 40+                 | dnf     | firewalld | dnf-automatic       | No   |
+----------------------------+---------+-----------+---------------------+------+

The code also recognizes CentOS and Rocky-compatible `ID` values. Support means
an explicit detection path and test fixture; it does not turn the fixture suite
into a live-system certification. See [docs/TESTING.md](docs/TESTING.md) for the
CI image matrix and its scope.

## What it hardens

- **SSH:** uses an OpenSSH drop-in, validates public keys and configuration, and
  writes `PasswordAuthentication no` only when the target account has a valid
  authorized key. Supplying `--admin-user` also disables direct root SSH login.
- **Kernel baseline:** applies a conservative sysctl configuration instead of an
  indiscriminate collection of network-tuning values.
- **fail2ban:** configures SSH brute-force protection using the host's native
  logging and firewall environment.
- **Firewall:** denies unsolicited inbound traffic by default. Ports 80 and 443
  are opened only when a web server is present. Otto never opens 9120 or 8642.
- **Updates:** enables `unattended-upgrades` or `dnf-automatic` without enabling
  automatic reboots.
- **Hermes service:** uses a dedicated non-admin account, loopback application
  listeners, restrictive filesystem access, and the sandbox detailed below.

## Security model

The systemd policy is an allow-list, not a collection of broad exceptions.
`ProtectSystem=strict` makes the host filesystem read-only to the service except
for named `ReadWritePaths`. Empty capabilities, `NoNewPrivileges`, private
temporary and device views, protected home and kernel interfaces, SUID/SGID
restrictions, personality locking, and a small address-family list reduce the
opportunities to escape or misuse the service.

`--site-root` intentionally adds a writable path. `--docker` intentionally adds
the service user to the `docker` group, which is root-equivalent and defeats much
of the isolation. Both choices should be explicit and narrow.

Read [docs/SECURITY.md](docs/SECURITY.md) for the threat model, every sandbox
directive, SSH recovery, secrets handling, and vulnerability reporting.

## Remote access

Hermes Mobile, Hermes Desktop, and the browser workspace use the **Webapp
listener** on `127.0.0.1:9120`. Otto supports registration through Nous Portal
OAuth and an HTTPS front end using one of these approaches:

- A **named Cloudflare Tunnel** with a stable hostname; or
- **Tailscale Serve** inside your tailnet, never Tailscale Funnel.

**Do not attach Cloudflare Access to the Webapp hostname.** Access inserts a
second sign-in wall in front of the Webapp's OAuth flow and breaks app pairing.
Do not use `trycloudflare` quick URLs: rotating hostnames break the registered
OAuth callback. The `hermes-mobile-app-connector` plugin provides mobile push
integration after pairing.

The optional OpenAI-compatible API server used by tools such as Open WebUI is a
**different listener** on `127.0.0.1:8642`, disabled by default. It is not the
Webapp and must not be exposed as a substitute for it.

Follow [docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md) for the full tunnel,
pairing, desktop, and verification procedure.

## Import and restore

Pass an existing Hermes backup during installation:

```bash
sudo bash otto.sh --import-backup /root/hermes-backup.tar.gz
```

Or select only the import module on an already installed host:

```bash
sudo bash otto.sh --only import \
  --import-backup /root/hermes-backup.zip
```

Accepted inputs are a directory, `.tar.gz`, `.tgz`, or `.zip`. `--hermes-home`
selects the destination when it differs from `/opt/hermes/.hermes`. Treat backup
archives as sensitive: they can contain state and credentials.

## Backups and rollback

Changed files are preserved beneath a timestamped directory:

```text
/root/otto-backups/20261226-120000-1234/
|-- MANIFEST.txt
|-- ROLLBACK.txt
`-- files/
    `-- etc/...
```

`MANIFEST.txt` lists preserved source paths; `ROLLBACK.txt` records the run and
basic restoration instructions. Restore only the files relevant to the change
you are reversing. For example, after choosing the correct backup directory:

```bash
BACKUP_DIR=/root/otto-backups/20261226-120000-1234
sudo cp -a "$BACKUP_DIR/files/etc/ssh/sshd_config" /etc/ssh/sshd_config
sudo sshd -t
sudo systemctl restart ssh.socket 2>/dev/null \
  || sudo systemctl reload ssh \
  || sudo systemctl reload sshd
```

Keep a working administrative session open while recovering SSH. A backup is not
an off-host disaster-recovery copy; protect and copy important backups separately.

## Testing and CI

```bash
bash tests/run_tests.sh
```

The dependency-free Bash suite uses temporary directories and `os-release`
fixtures to test distro detection, SSH key validation, idempotent file helpers,
backups, sandbox path accumulation, and the CLI surface.

CI has two jobs: ShellCheck plus `bash -n` on Ubuntu, and tests across Ubuntu
22.04/24.04/26.04, Debian 12/13, Rocky Linux 9, AlmaLinux 10, and Fedora latest.
See [docs/TESTING.md](docs/TESTING.md) and
[.github/workflows/ci.yml](.github/workflows/ci.yml).

## Roadmap

Near-term candidates, rather than promises or currently available features:

- Disposable-VM integration tests for real systemd, firewall, and SSH changes.
- More restore validation and rollback regression coverage.
- Additional distro images only when detection fixtures and CI coverage exist.
- Documentation refinements based on reproducible deployment reports.

## Contributing

Bug reports, focused fixes, distro fixtures, and documentation improvements are
welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), and use a **private
GitHub security advisory**, not a public issue, for suspected vulnerabilities.

Project layout and module order are documented in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Brand tokens and ASCII-art rules
are in [docs/BRANDING.md](docs/BRANDING.md).

## Disclaimer

Hermes Otto Config is an independent project by Chris Williams / Ottomated IT.
It is **not affiliated with, endorsed by, or supported by Nous Research**.
Hermes Agent is developed by Nous Research. Review changes before running them
as root, and test on a host you can recover through a console.

## License

Released under the [MIT License](LICENSE). Copyright (c) 2026 Chris Williams /
Ottomated IT.

[badge-bash]: https://img.shields.io/badge/bash-%3E%3D4.4-00ff41?style=for-the-badge&logo=gnu-bash&logoColor=white
[badge-shellcheck]: https://img.shields.io/badge/shellcheck-clean-00ff41?style=for-the-badge
[badge-platforms]: https://img.shields.io/badge/linux-distros-00ff41?style=for-the-badge&logo=linux&logoColor=white
