```text
   ____  ________________     __________  _   __________________
  / __ \/_  __/_  __/ __ \   / ____/ __ \/ | / / ____/  _/ ____/
 / / / / / /   / / / / / /  / /   / / / /  |/ / /_   / // / __  
/ /_/ / / /   / / / /_/ /  / /___/ /_/ / /|  / __/ _/ // /_/ /  
\____/ /_/   /_/  \____/   \____/\____/_/ |_/_/   /___/\____/  

+============================================================================+
|             DEFAULT DENY. EXPLICIT ALLOW. REVERSIBLE.                      |
+============================================================================+

user@vps ~ > sudo bash otto.sh --dry-run
```

# Hermes Otto Config

A distro-aware Bash bootstrapper that hardens a Linux server and installs Hermes
Agent as a sandboxed systemd service.

[![CI](https://img.shields.io/github/actions/workflow/status/ottomate-it/hermes-otto-config/ci.yml?style=for-the-badge&label=build)](https://github.com/ottomate-it/hermes-otto-config/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-00ff41?style=for-the-badge)](LICENSE)
[![Bash >=4.4](https://img.shields.io/badge/bash-%3E%3D4.4-00ff41?style=for-the-badge&logo=gnu-bash&logoColor=white)](CONTRIBUTING.md#style-rules)
[![ShellCheck clean](https://img.shields.io/badge/shellcheck-clean-00ff41?style=for-the-badge)](.github/workflows/ci.yml)
[![Platforms](https://img.shields.io/badge/linux-distros-00ff41?style=for-the-badge&logo=linux&logoColor=white)](#distro-support)

## Why this exists

I wanted to run Hermes Agent on a cloud VPS without leaving the front door open.
A freshly rented server has roughly the security posture of a hotel room with
the door propped open: fine until somebody wanders in. Hermes is useful because
it remembers things, reaches the network, and acts on your behalf — which is
also a fair description of what an attacker wants a program on your server to
do. So the host needs real Linux hardening: SSH locked down, a firewall that
denies by default, fail2ban watching the door, automatic security updates, and
the agent boxed into its own unprivileged account with a short list of places it
is allowed to write.

Hermes Otto Config exists so that setup is one command instead of an afternoon of
copy-pasting from six browser tabs. It asks a few questions, shows its plan,
backs up anything it is about to touch, and explains what each step does and why
it is doing it. Run it with `--dry-run` first and you can read every change
before a single byte moves — being easy to understand was a design goal, not a
bonus.

A word of honesty: this is a best-effort baseline, **not comprehensive and not
production-ready**. It is not going to out-think a determined attacker, and it
is not a substitute for reading the output and keeping your own backups. What it
aims to do is take most Linux distros you get from a hosting provider (Ubuntu,
Debian, RHEL, AlmaLinux, Rocky, Fedora) from "freshly rented" to "sensible
security defaults" quickly, reversibly, and without requiring a security team to
interpret the result.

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

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Dry run first: prints every action, changes nothing}}\\[4pt]
\color{#a8ff60}{\texttt{curl}}\color{#ffffb6}{\texttt{ -fsSL}}\color{#96cbfe}{\texttt{ https://raw.githubusercontent.com/ottomate-it/hermes-otto-config/main/bootstrap.sh}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ff6c60}{\texttt{  |}}\color{#a8ff60}{\texttt{ sudo bash}}\color{#ffffb6}{\texttt{ -s -- --dry-run}}
\end{array}}
```

Then run the same entry point without `--dry-run`:

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Happy with the plan? Apply it for real}}\\[4pt]
\color{#a8ff60}{\texttt{curl}}\color{#ffffb6}{\texttt{ -fsSL}}\color{#96cbfe}{\texttt{ https://raw.githubusercontent.com/ottomate-it/hermes-otto-config/main/bootstrap.sh}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ff6c60}{\texttt{  |}}\color{#a8ff60}{\texttt{ sudo bash}}
\end{array}}
```

The bootstrapper clones into `/opt/hermes-otto-config` by default and executes
`otto.sh`. Piping a script to a privileged shell is a trust decision; clone and
inspect the source first if that better fits your operating practice.

### From a local checkout

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Preview first}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --dry-run}}\\[4pt]
\color{#bbbbbb}{\texttt{# Apply for real}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}
\end{array}}
```

## Interactive and flag-driven use

With no `--yes`, Hermes Otto Config prompts only for values not already supplied. It asks for
the public Webapp URL and an optional SSH public key, shows the module plan, and
asks for confirmation. Leaving the key blank keeps password authentication
enabled; leaving the URL blank skips public Webapp configuration.

For repeatable provisioning, provide the choices as arguments:

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Unattended run: answer the questions up front}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --yes}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ffffb6}{\texttt{  --public-url}}\color{#96cbfe}{\texttt{ https://hermes.example.com}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ffffb6}{\texttt{  --ssh-key-file}}\color{#96cbfe}{\texttt{ /root/.ssh/authorized_keys}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ffffb6}{\texttt{  --site-root}}\color{#96cbfe}{\texttt{ /var/www/example}}
\end{array}}
```

A shell-style defaults file can be loaded with `--config`:

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Load saved defaults, preview only}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --config}}\color{#96cbfe}{\texttt{ /root/otto-local.conf}}\color{#ffffb6}{\texttt{ --dry-run}}
\end{array}}
```

Keep local configuration and secrets out of version control. See
[docs/SECURITY.md](docs/SECURITY.md) before adding credentials to a host.

## Command-line reference

Run Hermes Otto Config from a repository checkout with `sudo bash otto.sh [options]`. With no
options it starts an interactive wizard; the options below simply answer those
questions up front so the same command also works unattended.

### Options

| Option | What it does |
| --- | --- |
| `-y`, `--yes` | Run without asking questions and accept the defaults. Alias: `--non-interactive`. Safe unattended: password SSH login is disabled only when a valid public key is available. |
| `-n`, `--dry-run` | Preview mode. Print every action Hermes Otto Config would take, then exit without changing the host. Run this first. |
| `--config FILE` | Load saved defaults from a shell-style file (for example `OTTO_PUBLIC_URL="https://hermes.example.com"`). Flags given on the command line override the file. |
| `--only MODULE[,..]` | Run only the listed modules, in their normal order (see [Modules](#modules)). Example: `--only harden`. |
| `--skip MODULE[,..]` | Run every module except the listed ones. Example: `--skip webapp,import`. |
| `--public-url URL` | The public `https://` address people will open to reach the Hermes Webapp from a browser, the desktop app, or a phone. Required to enable the `webapp` module. |
| `--import-backup PATH` | Restore an existing Hermes backup from a directory, `.tar.gz`, `.tgz`, or `.zip`. This is what enables the `import` module. |
| `--admin-user NAME` | An existing sudo user account to log in with over SSH. When given, direct root SSH login is also disabled. |
| `--ssh-key KEY` | Authorize an SSH public key (paste it from your password manager) so key-based login works before password login is switched off. |
| `--ssh-key-file PATH` | Read the SSH public key from a file instead of pasting it on the command line. |
| `--site-root PATH` | Allow Hermes to write to one more directory inside its sandbox (for example a website root). Repeat the option to allow several directories. |
| `--hermes-user NAME` | Unix account the Hermes service runs as. Default: `hermes`. |
| `--hermes-home DIR` | Directory holding Hermes configuration, memory, and skills. Default: `/opt/hermes/.hermes`. |
| `--no-webapp` | Skip the `webapp` module. Chat gateway only; no browser or mobile remote access. |
| `--docker` | Let Hermes use Docker by adding the service account to the `docker` group. Warning: the `docker` group is root-equivalent. Only use it if Hermes must manage containers. |
| `--no-banner` | Do not print the ASCII banner. |
| `--debug` | Print verbose internal logging while Hermes Otto Config runs (useful for troubleshooting). |
| `--version` | Print the Hermes Otto Config version and exit. |
| `-h`, `--help` | Print the built-in option reference and exit. |


### Modules

Hermes Otto Config is built from seven modules that run in a fixed order:

```text
+--------+    +------+    +--------+    +--------+    +--------+    +--------+    +--------+
| audit  | -> | deps | -> | harden | -> | hermes | -> | webapp | -> | import | -> | verify |
+--------+    +------+    +--------+    +--------+    +--------+    +--------+    +--------+
```

Each module does one job. It checks before it changes anything, backs up every
file it replaces, and can be re-run safely. Use `--only` or `--skip` to run a
subset of them.

| Module | What it does | Why it matters |
| --- | --- | --- |
| `audit` | Read-only inventory of the host: SSH settings, firewall rules, fail2ban, automatic updates, Docker, and listening ports. Copies every configuration file Hermes Otto Config might change into `/root/otto-backups/<timestamp>/` with `MANIFEST.txt` and `ROLLBACK.txt`. | Changes nothing. Shows the server's starting point and gives you the exact files to restore if you ever want to undo a change. |
| `deps` | Installs the packages Hermes Otto Config depends on — `curl`, `git`, the SSH server, `fail2ban`, the firewall (`ufw` or `firewalld`), and the automatic-update service — using `apt-get` or `dnf` for your distro, adding EPEL on RHEL-family hosts when needed. Then verifies the commands exist. | The hardening and Hermes modules need these tools. Running `deps` by itself lets you see what would be installed before anything else changes. |
| `harden` | Applies the security baseline: an SSH drop-in that turns off password login (only after confirming a valid key is in place), a conservative `sysctl` kernel baseline, fail2ban, a default-deny firewall that opens ports 80 and 443 only when a web server exists, and automatic security updates without automatic reboots. Every change is validated; a broken `sshd` configuration is rolled back automatically. | Blocks the most common attacks on internet-facing servers while keeping your own login working. |
| `hermes` | Creates the non-admin `hermes` account, installs Hermes Agent as that user, locks down the Hermes home directory (`.env` becomes mode `600`), installs the `systemd` service, layers the explicit-allow sandbox drop-in over it, then restarts and checks the service. | Runs Hermes as a boot-time system service without admin rights, able to write only where you explicitly allow. |
| `webapp` | Configures remote access to the Hermes Webapp: signs in through Nous Portal OAuth, registers `--public-url`, starts the Webapp on loopback `127.0.0.1:9120`, installs and enables the mobile connector plugin, and prints the Cloudflare Tunnel or Tailscale Serve steps and phone pairing instructions. | Lets the Hermes phone and desktop apps reach the server without opening a public port. When no `--public-url` is set it changes nothing and only prints how to enable it later. |
| `import` | Restores an existing Hermes backup — a directory or an archive — into the Hermes home. Rejects unsafe archive entries (path traversal, symlinks), backs up what is already there, restores the files, and fixes ownership and permissions. | Moves your existing Hermes memory, skills, and settings to the new server in one step. Runs only when `--import-backup` is given. |
| `verify` | Prints the final state: effective `sshd` settings, firewall status, `hermes-gateway` service status, a reminder that Docker-published ports bypass the firewall, the backup path, and the commands to restore SSH or follow the logs. | Confirms what actually took effect and hands you the rollback and troubleshooting commands. |

Examples — run a single module, restore a backup, or skip one part:

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --only}}\color{#eeeeee}{\texttt{ harden}}\color{#bbbbbb}{\texttt{  # just the security baseline}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --only}}\color{#eeeeee}{\texttt{ import}}\color{#ffffb6}{\texttt{ --import-backup}}\color{#96cbfe}{\texttt{ /root/hermes-backup.tar.gz}}\color{#bbbbbb}{\texttt{  # restore a backup}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --skip}}\color{#eeeeee}{\texttt{ webapp}}\color{#ffffb6}{\texttt{ --yes}}\color{#bbbbbb}{\texttt{  # unattended, chat gateway only}}
\end{array}}
```

### New to Linux? Terms used in this section

| Term | What it means here |
| --- | --- |
| SSH | Encrypted remote login to the server from your computer. |
| SSH public key | A login credential stored on the server that lets you sign in without a password; your private key stays on your computer. |
| `sshd` | The SSH server program running on the server that accepts those logins. |
| `sudo` | Runs a command with administrator (root) privileges. |
| Firewall | A filter that decides which network connections reach the server. "Default deny" means all inbound connections are blocked unless explicitly allowed. |
| `fail2ban` | Watches login logs and temporarily blocks IP addresses that keep failing to sign in. |
| `sysctl` | Settings for the Linux kernel (networking, memory, and security behaviour). |
| `systemd`, unit, drop-in | `systemd` is the Linux service manager that starts and watches background programs. A unit is a service's definition file; a drop-in is a small extra file layered on top of it to add settings without editing the original. |
| Loopback (`127.0.0.1`) | The server itself. A program listening on loopback is reachable only from the server, so a tunnel must be placed in front of it. |

## Distro support

| Distribution | Package | Firewall | Automatic updates | EPEL |
| --- | --- | --- | --- | --- |
| Debian 12+ | `apt-get` | `ufw` | `unattended-upgrades` | No |
| Ubuntu 22.04+ | `apt-get` | `ufw` | `unattended-upgrades` | No |
| RHEL 9+ | `dnf` | `firewalld` | `dnf-automatic` | Yes |
| AlmaLinux 9+ | `dnf` | `firewalld` | `dnf-automatic` | Yes |
| Rocky Linux 9+ | `dnf` | `firewalld` | `dnf-automatic` | Yes |
| Fedora 40+ | `dnf` | `firewalld` | `dnf-automatic` | No |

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
  are opened only when a web server is present. Hermes Otto Config never opens 9120 or 8642.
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
listener** on `127.0.0.1:9120`. Hermes Otto Config supports registration through Nous Portal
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

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Restore an existing backup while installing}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --import-backup}}\color{#96cbfe}{\texttt{ /root/hermes-backup.tar.gz}}
\end{array}}
```

Or select only the import module on an already installed host:

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Import only: restores the backup into the Hermes home}}\\[4pt]
\color{#a8ff60}{\texttt{sudo bash}}\color{#eeeeee}{\texttt{ otto.sh}}\color{#ffffb6}{\texttt{ --only}}\color{#eeeeee}{\texttt{ import }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ffffb6}{\texttt{  --import-backup}}\color{#96cbfe}{\texttt{ /root/hermes-backup.zip}}
\end{array}}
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

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Undo: restore one file from the backup, then validate}}\\[4pt]
\color{#ff9cfe}{\texttt{BACKUP_DIR}}\color{#ff6c60}{\texttt{=}}\color{#96cbfe}{\texttt{/root/otto-backups/20261226-120000-1234}}\\[4pt]
\color{#a8ff60}{\texttt{sudo cp}}\color{#ffffb6}{\texttt{ -a}}\color{#c6c5fe}{\texttt{ "$BACKUP_DIR/files/etc/ssh/sshd_config"}}\color{#96cbfe}{\texttt{ /etc/ssh/sshd_config}}\\[4pt]
\color{#a8ff60}{\texttt{sudo sshd}}\color{#ffffb6}{\texttt{ -t}}\\[4pt]
\color{#a8ff60}{\texttt{sudo systemctl}}\color{#eeeeee}{\texttt{ restart ssh.socket}}\color{#ff6c60}{\texttt{ 2>}}\color{#96cbfe}{\texttt{/dev/null}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ff6c60}{\texttt{  ||}}\color{#a8ff60}{\texttt{ sudo systemctl}}\color{#eeeeee}{\texttt{ reload}}\color{#a8ff60}{\texttt{ ssh}}\color{#eeeeee}{\texttt{ }}\color{#ff73fd}{\backslash}\\[4pt]
\color{#ff6c60}{\texttt{  ||}}\color{#a8ff60}{\texttt{ sudo systemctl}}\color{#eeeeee}{\texttt{ reload}}\color{#a8ff60}{\texttt{ sshd}}
\end{array}}
```

Keep a working administrative session open while recovering SSH. A backup is not
an off-host disaster-recovery copy; protect and copy important backups separately.

## Testing and CI

```math
\bbox[#000000,12pt,border:1px solid #4f4f4f]{\begin{array}{l}
\color{#bbbbbb}{\texttt{# Run the local test suite}}\\[4pt]
\color{#a8ff60}{\texttt{bash}}\color{#eeeeee}{\texttt{ tests/run_tests.sh}}
\end{array}}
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
