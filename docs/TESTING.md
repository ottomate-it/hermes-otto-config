# Testing

The default suite is plain Bash. It tests detection logic and shared helpers
without changing the host firewall, SSH service, packages, or Hermes state.

## Run the suite

From the repository root:

```bash
bash tests/run_tests.sh
```

Requirements are Bash 4.4+, standard Unix userland tools, and `ssh-keygen` from
the OpenSSH client tools. The runner creates real temporary SSH keys and isolated
backup/test directories with `mktemp`, then removes them through an exit trap.

A successful run prints one `ok` line per assertion and a final count in the form:

```text
N passed, 0 failed
```

The actual count is intentionally not hard-coded here; it changes as assertions
are added. Any failure prints the assertion name and returns a non-zero status.
Run the whole suite; the current runner has no test-name filter.

Also run the checks used by CI:

```bash
for file in otto.sh bootstrap.sh lib/*.sh tests/*.sh; do
  bash -n "$file"
done
shellcheck otto.sh bootstrap.sh lib/*.sh tests/*.sh
```

Neither the suite nor these checks is a substitute for testing a real hardening
run in a disposable VM with console access.

## What the fixtures cover

Files under `tests/fixtures/` are small `os-release` samples passed directly to
`detect_distro`. Assertions verify the detected ID, family, package manager,
automatic-update package, firewall package, SSH service name, and EPEL decision.

+------------------------------+----------+---------+-----------------+------+
| FIXTURE                      | FAMILY   | PACKAGE | FIREWALL        | EPEL |
+------------------------------+----------+---------+-----------------+------+
| os-release-ubuntu-2604       | debian   | apt-get | ufw             | No   |
| os-release-ubuntu-2404       | debian   | apt-get | ufw             | No   |
| os-release-debian-13         | debian   | apt-get | ufw             | No   |
| os-release-debian-12         | debian   | apt-get | ufw             | No   |
| os-release-rocky-9           | rhel     | dnf     | firewalld       | Yes  |
| os-release-alma-10           | rhel     | dnf     | firewalld       | Yes  |
| os-release-fedora-42         | rhel     | dnf     | firewalld       | No   |
| os-release-arch              | rejected | n/a     | n/a             | n/a  |
+------------------------------+----------+---------+-----------------+------+

The Arch fixture asserts an unsupported distribution is rejected rather than
silently selecting a package manager.

Beyond detection, the suite covers:

- Accepting a generated Ed25519 public key and rejecting malformed key text.
- Counting only valid authorized keys while ignoring comments and blank lines.
- Idempotent `append_once` behavior when the same line is added twice.
- Atomic file writes, preservation of the original in a temporary backup root,
  manifest contents, and rollback-note creation.
- Accumulation and de-duplication of extra `ReadWritePaths` entries.
- `otto.sh --version`, `otto.sh --help`, and rejection of an unknown flag.

The suite sources `lib/common.sh` and `lib/distro.sh`; it does not execute the
main hardening flow. Temporary backups are redirected through
`OTTO_BACKUP_ROOT`.

## CI matrix

`.github/workflows/ci.yml` contains two jobs with `contents: read` permission.

The **lint** job runs on `ubuntu-latest`, installs ShellCheck with `apt`, then:

1. runs `bash -n` over every `.sh` file discovered by Bash `globstar`; and
2. runs ShellCheck over the same file set.

The **test** job uses a fail-slower container matrix (`fail-fast: false`) and runs
`bash tests/run_tests.sh` in each image after installing the OpenSSH client test
dependency:

+--------------------------------------+
| CONTAINER IMAGE                      |
+--------------------------------------+
| ubuntu:22.04                         |
| ubuntu:24.04                         |
| ubuntu:26.04                         |
| debian:12                            |
| debian:13                            |
| rockylinux:9                         |
| almalinux:10                         |
| fedora:latest                        |
+--------------------------------------+

The images exercise shell and userland differences across distro families. They
do **not** boot full systems, exercise systemd hardening, prove firewall behavior,
or perform a real Hermes installation. No Docker daemon is required for the
local suite; GitHub Actions supplies the container runtime in CI.

Keep `fedora:latest` as a moving signal and add a versioned fixture when a new
Fedora behavior needs a regression test. If a moving image fails, capture the
actual parsed `/etc/os-release` and dependency output before changing support
claims.

## Adding a distribution

1. **Add an `os-release` fixture.** Name it
   `tests/fixtures/os-release-NAME-VERSION`. Preserve representative `ID`,
   `VERSION_ID`, `ID_LIKE`, and `PRETTY_NAME` values from the target image.
2. **Extend detection deliberately.** Update the appropriate case in
   `lib/distro.sh`: Debian-compatible hosts use `apt-get`, ufw, and
   `unattended-upgrades`; RHEL-compatible hosts use `dnf`, firewalld, and
   `dnf-automatic`. Set a real tested version floor and EPEL requirement.
3. **Add assertions.** Extend the distro matrix in `tests/run_tests.sh` with one
   `check_distro` invocation and every expected backend value. Add an unsupported
   fixture when testing rejection rather than support.
4. **Add CI coverage.** Add a maintained container image to the matrix in
   `.github/workflows/ci.yml` when one is available. Do not add an image as a
   substitute for a fixture, or a fixture as a substitute for the image when the
   platform is claimed in CI.
5. **Check family details.** Verify package names, SSH service/socket behavior,
   EPEL needs, update timer names, firewall backend selection, IPv6 behavior, and
   OpenSSH paths. These are runtime integration concerns, not just ID parsing.
6. **Run and review.** Run the suite locally and all syntax/ShellCheck checks.
   Describe live VM testing separately if performed; never report fixture success
   as a successful full provisioning run.
7. **Update support docs.** Change the README matrix, changelog, and any affected
   operational guidance in the same pull request.

Example fixture shape:

```sh
ID=debian
VERSION_ID="13"
ID_LIKE="debian"
PRETTY_NAME="Example Linux 13"
```

This illustrates fields, not a supported `ID=debian` derivative by itself. Real
fixtures should come from real images, and derivatives may need their own `ID`
mapping. Do not edit fixture values merely to make an expected answer pass.

## Integration-test safety

A full run requires root and makes persistent changes. Use a disposable VM or
host with a known-good snapshot and console access, keep a second administrative
session open, and start with:

```bash
sudo bash otto.sh --dry-run
```

Before a key-only SSH test, prove a new key-based login. Before rollback testing,
preserve an independent snapshot. Do not test destructive recovery solely by
using the same backup mechanism whose failure you are trying to detect.
