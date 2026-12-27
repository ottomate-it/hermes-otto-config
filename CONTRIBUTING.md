# Contributing to Hermes Otto Config

Thanks for helping make server bootstrapping safer and easier to inspect. Small,
reproducible changes are preferred over broad rewrites.

## Security reports

Do not open a public issue for a suspected vulnerability, exposed credential,
SSH lockout exploit, or sandbox escape. Use the private reporting process in
[docs/SECURITY.md](docs/SECURITY.md).

## Development setup

Requirements:

- Bash 4.4 or newer
- Coreutils and OpenSSH client tools for the test suite
- ShellCheck for linting
- A supported Linux distribution for integration testing

Clone your fork, create a focused branch, and inspect the entry points before
changing modules:

```bash
git clone https://github.com/YOUR-USER/hermes-otto-config.git
cd hermes-otto-config
bash otto.sh --help
bash tests/run_tests.sh
```

Use a disposable VM for anything beyond the unit/fixture suite. The tests avoid
host hardening, but a real `otto.sh` run changes packages, SSH, firewall rules,
sysctl, and systemd. Never use your only production server as a test target.

## Style rules

### Bash and correctness

- Target **Bash 4.4+**. Do not rely on newer Bash-only behavior.
- Use `#!/usr/bin/env bash` for entry points and strict mode appropriate to the
  context. Application entry points use `set -euo pipefail`.
- Quote expansions, declare function-local variables with `local`, and prefer
  `printf` over uncontrolled `echo` output.
- Keep modules single-purpose. Reuse helpers from `lib/common.sh` and distro
  abstractions from `lib/distro.sh` instead of copying platform branches.
- Check commands before use and fail loudly with an actionable error.
- Add a ShellCheck suppression only when necessary, with a short reason on the
  same or preceding line.
- Use `docs/ARCHITECTURE.md` as the guide to module boundaries and run order.

### Never create a SIGPIPE false failure

Under `set -o pipefail`, never pipe a producer such as `sshd -T` into `grep -q`.
`grep` can exit after a match, the producer receives SIGPIPE, and the pipeline
fails even though the match succeeded.

Wrong:

```bash
sshd -T | grep -q '^passwordauthentication no$'
```

Correct: capture first, then inspect the captured value.

```bash
sshd_output="$(sshd_effective)"
grep -Ei '^(permitrootlogin|passwordauthentication) ' <<< "$sshd_output"
```

A direct `grep -q` against a regular file is not the same producer/SIGPIPE case.

### Backup before write

- Call `backup_path` before a direct change, or use `write_file_atomic` and
  `append_once`, which integrate with the backup helpers.
- Preserve the original path under the run's backup directory and ensure the
  file appears in `MANIFEST.txt`.
- Provide rollback guidance when introducing a new class of system change.
- Never replace a configuration file without validating the new configuration
  when the owning service supplies a validator.

### Idempotency and dry-run support

A second run should produce the same state without duplicate lines, users, keys,
rules, or paths.

- Detect current state before adding it.
- Route state-changing commands through `run`, or print the equivalent action
  explicitly when `DRY_RUN=1`.
- A dry run must not install packages, edit files, restart services, create
  users, register public URLs, or alter credentials.
- Keep temporary files and test backups in temporary directories with cleanup.
- Do not disable password authentication unless a valid target key exists, and
  run `sshd -t` before reload. Keep lockout safety ahead of convenience.

For remote-access behavior, follow the constraints in
[docs/REMOTE-ACCESS.md](docs/REMOTE-ACCESS.md): loopback listeners, stable named
tunnels or Tailscale Serve, no Cloudflare Access wall, and no public 9120/8642
firewall rule.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/).
The common form is:

```text
type(optional-scope): concise imperative summary
```

Examples:

```text
fix(ssh): preserve password auth without a valid key
feat(distro): add Debian 13 detection fixture
test(backup): cover nested manifest paths
docs(security): explain Docker published-port behavior
ci: add AlmaLinux 10 to the test matrix
```

Use `feat`, `fix`, `docs`, `test`, `ci`, `refactor`, `perf`, `build`, or `chore`
as appropriate. Mark a breaking change with `!` and explain the migration in the
commit body. Do not hide unrelated formatting or behavior changes in a commit.

## Tests and documentation

Before opening a pull request, run:

```bash
bash tests/run_tests.sh
for file in otto.sh bootstrap.sh lib/*.sh tests/*.sh; do
  bash -n "$file"
done
shellcheck otto.sh bootstrap.sh lib/*.sh tests/*.sh
```

Add or update fixtures for behavior changes. If you add a distro, follow
[docs/TESTING.md](docs/TESTING.md#adding-a-distribution). Update user-facing
documentation whenever flags, ports, files, safety properties, or module
behavior change. Do not document planned behavior as if it exists.

## Pull request process

1. Search existing issues and pull requests for duplicate work.
2. Keep the change focused and describe the operational risk, especially around
   SSH, firewall, systemd, backup restoration, and service writability.
3. Include the commands used to test the change and their results. Name the
   distro and version used for integration tests.
4. Complete the pull request checklist and link the relevant issue.
5. Expect review for idempotency, dry-run behavior, backups, least privilege,
   shell correctness, and cross-distro effects.
6. Make requested changes in the same branch and keep discussion in the pull
   request so the reasoning remains visible.

By contributing, you agree that your work is distributed under the repository's
[MIT License](LICENSE).
