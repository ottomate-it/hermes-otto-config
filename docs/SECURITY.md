# Security

Hermes Otto Config reduces host and service attack surface while keeping changes
inspectable and recoverable. It does not make a host invulnerable, and it does
not replace patching, console access, off-host backups, or application-level
access control.

## Threat model

### Assets and trust boundaries

The protected assets are administrative SSH access, host integrity, Hermes state
and credentials, files intentionally exposed to the agent, and the Webapp/API
listeners. The important boundaries are the public network to host firewall, the
unprivileged Hermes account to root, the service to the host filesystem and
kernel, and the remote client to the Webapp OAuth gate.

The primary threats are unsolicited inbound connections, SSH password spraying,
stale vulnerable packages, a compromised process escalating privileges, an agent
writing outside its intended workspace, accidental public exposure of loopback
listeners, leaked backup credentials, and an SSH change that locks out the owner.

The operator is trusted, and root can always override these controls. Malicious
root, a compromised kernel, provider-side compromise, malicious models or prompts
that use permissions deliberately granted to the agent, denial of service, and
the security of third-party tunnel or identity providers are outside the tool's
containment guarantee.

## Service account and filesystem allow-list

Hermes runs as a dedicated non-admin account. It is not granted sudo access, and
is not added to the `docker` group unless `--docker` is explicitly supplied.
Otto layers its policy over the generated `hermes-gateway` unit in
`/etc/systemd/system/hermes-gateway.service.d/90-otto-hardening.conf` so unit regeneration
does not silently discard the sandbox.

`ProtectSystem=strict` is paired with named `ReadWritePaths`; a writable path is
an intentional hole in an otherwise read-only service filesystem. Each repeated
`--site-root` grants the service write access to that path. Grant the narrowest
useful directory, not `/`, `/etc`, `/root`, or a parent containing unrelated
secrets.

## What the sandbox directives do

- **`ProtectSystem=strict`**: mounts the filesystem hierarchy read-only for the
  service, except explicitly named writable paths and essential API filesystems.
  This limits modification of binaries, host configuration, and other data.
- **`ReadWritePaths=...`**: restores write access only to selected Hermes state
  and operator-approved directories. Without it, `ProtectSystem=strict` would be
  a globally writable exception rather than an allow-list.
- **`CapabilityBoundingSet=`** (empty): drops all Linux capabilities from the
  service's bounding set. This prevents the process or its children from gaining
  privileged operations through file capabilities.
- **`NoNewPrivileges=yes`**: prevents the process and its children from gaining
  new privileges through set-user-ID, set-group-ID, or file-capability execution.
- **`PrivateTmp=yes`**: gives the service separate `/tmp` and `/var/tmp` views,
  reducing cross-service temporary-file snooping and interference.
- **`ProtectHome=yes`**: makes `/home`, `/root`, and `/run/user` inaccessible,
  protecting user homes, root files, and per-user runtime state.
- **`ProtectKernelTunables=yes`**: makes writable kernel and process tuning
  interfaces read-only, including relevant `/proc` and `/sys` controls.
- **`ProtectKernelModules=yes`**: denies direct kernel module loading and
  unloading operations by the service.
- **`ProtectControlGroups=yes`**: makes the control-group hierarchy read-only,
  preventing the service from rewriting resource and process membership control.
- **`ProtectClock=yes`**: blocks changes to the system clock and related
  time-control interfaces.
- **`RestrictSUIDSGID=yes`**: prevents setting set-user-ID or set-group-ID bits
  when creating or changing files.
- **`LockPersonality=yes`**: prevents changing the execution domain personality,
  reducing access to alternate ABI behavior.
- **`PrivateDevices=yes`**: provides a minimal private device view rather than
  unrestricted access to physical host devices.
- **`RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6 AF_NETLINK`**: allows Unix
  sockets for local IPC, IPv4/IPv6 for normal networking, and Netlink for network
  and name-resolution behavior. Other socket families are unavailable.
  Removing `AF_NETLINK` can break expected networking tooling.

These controls complement rather than replace service-user permissions. Inspect
the effective unit after a change:

```bash
sudo systemctl cat hermes-gateway
sudo systemctl show hermes-gateway \
  -p ProtectSystem -p ReadWritePaths -p NoNewPrivileges \
  -p CapabilityBoundingSet -p RestrictAddressFamilies
sudo systemd-analyze security hermes-gateway
```

`systemd-analyze security` is an inspection aid, not a proof of safety or a
required numeric score.

## SSH lockout prevention and recovery

Before disabling password authentication, Otto requires a valid public key in
the target account's `authorized_keys`. It also checks OpenSSH configuration with
`sshd -t` and can inspect effective settings with `sshd -T`. Use
`--ssh-key-file` or `--ssh-key` to supply the key, and test a **new** key-based
connection before closing the administrative session that launched Otto.

Prevention checklist:

1. Keep the current root or sudo session open.
2. Confirm the private key is on your client; a public key alone cannot sign in.
3. From another terminal, log in as the intended account using that key.
4. Confirm sudo access if `--admin-user` was used.
5. Only then close older sessions.

If a reload does cause lockout, use the provider's serial console, out-of-band
KVM, recovery system, or another still-authenticated session. Do not firewall off
your own recovery path while diagnosing the problem.

```bash
# Identify the effective SSH values and validate the on-disk configuration.
sudo sshd -T
sudo sshd -t

# Inspect the run's preserved files and restoration note.
sudo cat /root/otto-backups/BACKUP-ID/MANIFEST.txt
sudo cat /root/otto-backups/BACKUP-ID/ROLLBACK.txt
```

Replace `BACKUP-ID` with the actual timestamped directory. Restore the specific
saved SSH files listed in that manifest. For example:

```bash
BACKUP_DIR=/root/otto-backups/BACKUP-ID
sudo cp -a "$BACKUP_DIR/files/etc/ssh/sshd_config" /etc/ssh/sshd_config
sudo sshd -t
sudo systemctl restart ssh.socket 2>/dev/null \
  || sudo systemctl reload ssh \
  || sudo systemctl reload sshd
```

An SSH drop-in is often the file that changed. If it did not exist before the
run, there will be no old copy to restore; from the console, remove or correct
the Otto-managed drop-in identified by the manifest, then validate and reload.
Do not remove unrelated distribution or administrator drop-ins. Keep the recovery
session connected until a fresh key-based login succeeds.

Backups are restoration material, not a one-command rollback system. Review each
path before copying it back.

## Secrets and backup handling

- Hermes credentials belong in `HERMES_HOME/.env` (by default
  `/opt/hermes/.hermes/.env`) with mode `600`, not in a systemd `Environment=`
  line. Unit files can be readable by other users.
- Never commit `.env`, private keys, OAuth tokens, tunnel credentials, API keys,
  personal configuration, or backup archives.
- `--ssh-key` accepts a **public** key. Never pass a private key to Otto.
- `--config` sources a shell-style file as root. Use only a trusted,
  root-controlled file and do not put secrets in a world-readable copy.
- Imported backups may contain `auth.json`, `.env`, session transcripts, tokens,
  and other sensitive state. Encrypt their transport and storage, restrict their
  ownership and permissions, and delete staging copies according to your data
  retention policy.
- Redact logs before attaching them to issues or pull requests. Rotate any secret
  that was accidentally disclosed; deleting the message is not sufficient.

Check the installed service state's metadata without printing its contents:

```bash
sudo stat -c '%a %U:%G %n' /opt/hermes/.hermes/.env
sudo namei -l /opt/hermes/.hermes/.env
```

## Firewall and Docker caveats

Otto's default-deny policy opens web ports 80/443 only when a web server is
present. It never adds inbound rules for 9120 or 8642. The Cloudflare Tunnel and
Tailscale approaches do not require making the Webapp listener public.

Docker-published ports can bypass ufw or firewalld because Docker programs its
own packet-filtering chains. A mapping such as `-p 8080:8080` may be reachable
even when the host firewall appears closed. Bind container publications to
loopback when appropriate:

```bash
docker run -p 127.0.0.1:8080:8080 IMAGE
```

Do not publish the Hermes listeners through Docker. The separate `--docker`
option adds the Hermes service account to the `docker` group; Docker control is
root-equivalent. That option materially weakens the sandbox boundary and should
be used only when that consequence is accepted.

## Cloudflare Access and remote authentication

Do not put Cloudflare Access in front of the Webapp hostname. Hermes Mobile and
Desktop must reach the Webapp's own Nous Portal OAuth sign-in gate; an additional
Access interstitial breaks that flow and pairing. Use a named Cloudflare Tunnel
with a stable DNS hostname, and do not use rotating `trycloudflare` URLs.

Tailscale Serve must remain tailnet-only. Tailscale Funnel creates public
exposure and is not the supported alternative. See
[REMOTE-ACCESS.md](REMOTE-ACCESS.md) for the supported configurations.

## Report a vulnerability

Use a **private GitHub security advisory** rather than a public issue:

[Open a private security advisory](https://github.com/ottomate-it/hermes-otto-config/security/advisories/new)

Include the affected version or commit, distro and version, impact, reproduction
steps, relevant non-sensitive logs, and any proposed mitigation. Do not include
live credentials or private user data. If a credential was exposed during
testing, rotate it before sharing redacted evidence.

Potential sandbox escapes, SSH lockout bypasses, unintended public listeners,
unsafe archive extraction, secret disclosure, and rollback failures are
especially useful reports. The maintainer can use the private advisory to discuss
reproduction, coordinate a fix, and disclose without exposing users prematurely.

## Supported versions

Security fixes target the newest patch in the current release line.

+---------------------+-------------------------------------------------------+
| VERSION             | SUPPORT STATUS                                        |
+---------------------+-------------------------------------------------------+
| 0.1.x, latest patch | Supported; upgrade when a newer patch is released.    |
| Older 0.1.x patches | Unsupported; update to the latest patch first.        |
| Unreleased branches | Not supported for production security updates.        |
+---------------------+-------------------------------------------------------+

Only 0.1.0 exists at initial publication, so it is the initial supported target.
