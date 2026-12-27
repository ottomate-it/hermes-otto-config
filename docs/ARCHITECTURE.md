# Architecture

Hermes Otto Config is a bash bootstrapper that turns a fresh Linux server into a
hardened host running [Hermes Agent](https://hermesagent.com/) as a sandboxed
systemd service. It is designed to be run twice: once with `--dry-run`, once for real.

## Flow

```
preflight → banner → distro detect → audit+backup → dependencies → hardening
        → Hermes install (user, service, sandbox) → Webapp/tunnel → import → verify
```

| Stage | File | Responsibility |
| --- | --- | --- |
| Entry | `bootstrap.sh` | curl-able installer: clones the repo, execs `otto.sh` |
| CLI | `otto.sh` | argument parsing, interactive wizard, module ordering, verification |
| Shared | `lib/common.sh` | logging, prompts, backups, atomic writes, SSH + key helpers |
| Distro | `lib/distro.sh` | distro detection, apt/dnf abstraction, EPEL, firewall backend, auto-updates |
| Audit | `lib/audit.sh` | posture snapshot: firewall, fail2ban, sshd, unattended updates, Docker, listeners; backs up everything it finds |
| Deps | `lib/deps.sh` | installs openssh-server, curl, git, ufw/firewalld, fail2ban, auto-updates |
| Hardening | `lib/harden.sh` | SSH drop-in, sysctl baseline, fail2ban jail, firewall rules, auto-updates |
| Hermes | `lib/hermes.sh` | dedicated user, Hermes install, `gateway install --system`, sandbox drop-in, .env perms |
| Remote access | `lib/webapp.sh` | Webapp listener on 127.0.0.1:9120, Nous OAuth registration, Cloudflare Tunnel/Tailscale Serve guidance, mobile connector plugin |
| Import | `lib/backup.sh` | validates and restores an existing Hermes backup into HERMES_HOME |

## Design rules

1. **Default deny, explicit allow.** Firewall denies inbound by default; the systemd
   sandbox is read-only except named `ReadWritePaths`; capabilities are dropped;
   allowed address families are enumerated; the service user is not in `sudo` or `docker`.
2. **Reversible.** Every file replaced is copied to `/root/otto-backups/<timestamp>/files/…`
   first, with a `MANIFEST.txt` and `ROLLBACK.txt`.
3. **Idempotent.** Re-running the tool never duplicates lines, keys, users, or rules.
4. **Lockout-safe SSH.** `PasswordAuthentication no` is only written when at least one
   valid public key exists in the target account's `authorized_keys`; `sshd -t` must pass;
   effective values are verified with `sshd -T` (captured, never piped into `grep -q`
   under `pipefail`).
5. **Dry-run first.** `--dry-run` prints every command instead of executing it.
6. **Distro abstraction, not distro guessing.** apt vs dnf, ufw vs firewalld,
   unattended-upgrades vs dnf-automatic, EPEL on RHEL-family.
7. **No secrets in the repo or in unit files.** `.env` lives in `HERMES_HOME` mode 600.
8. **Small dependency surface.** bash ≥4.4, coreutils, openssh-client tools. Tests are
   plain bash with mocked `os-release` fixtures; CI runs shellcheck + the test suite.

## Hermes specifics the design relies on

- `hermes gateway install --system --run-as-user <user>` writes
  `/etc/systemd/system/hermes-gateway.service` with `ExecStart`, `WorkingDirectory`,
  `Environment` (HOME, HERMES_HOME, PATH) and `Restart=always`. Hardening is layered on
  with a drop-in at `/etc/systemd/system/hermes-gateway.service.d/90-otto-hardening.conf` so
  Hermes regenerating the unit does not remove the sandbox.
- Hermes Mobile/Desktop connect to the **Webapp listener** (default `127.0.0.1:9120`),
  not to the Telegram/Discord polling gateway. Remote access = loopback listener +
  named Cloudflare Tunnel or Tailscale Serve + Nous Portal OAuth
  (`hermes auth add nous`, `hermes webapp register --public-url …`).
  Cloudflare Access must NOT be put in front of that hostname (it breaks the app OAuth gate).
- The optional OpenAI-compatible **API server** for Open WebUI is a different listener
  (`127.0.0.1:8642`) and is left disabled unless explicitly enabled.
- The push connector plugin is `hermes-mobile-app-connector` (device pairing, E2E-encrypted previews).
