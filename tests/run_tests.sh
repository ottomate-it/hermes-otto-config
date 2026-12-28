#!/usr/bin/env bash
# tests/run_tests.sh — dependency-free test suite (bash ≥4.4). Run from repo root: bash tests/run_tests.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export NO_COLOR=1 OTTO_NO_BANNER=1
OTTO_BACKUP_ROOT="$(mktemp -d)"
export OTTO_BACKUP_ROOT
TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP" "$OTTO_BACKUP_ROOT"' EXIT

PASS=0; FAIL=0; FAILED_NAMES=()
pass() { PASS=$((PASS+1)); printf 'ok   %s\n' "$1"; }
fail() { FAIL=$((FAIL+1)); FAILED_NAMES+=("$1"); printf 'FAIL %s — %s\n' "$1" "${2:-}" >&2; }
assert_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected [$2] got [$3]"; fi; }
assert_true() { local name="$1"; shift; if ( "$@" ) >/dev/null 2>&1; then pass "$name"; else fail "$name" "command failed: $*"; fi; }
assert_false() { local name="$1"; shift; if ( "$@" ) >/dev/null 2>&1; then fail "$name" "expected failure: $*"; else pass "$name"; fi; }
assert_file_contains() { if grep -qF "$3" "$2"; then pass "$1"; else fail "$1" "$2 missing [$3]"; fi; }

# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"
# shellcheck source=lib/distro.sh
source "$ROOT/lib/distro.sh"

# quiet the distro detection success line in tests
ok() { :; }

# --- 1. distro matrix ----------------------------------------------------------
check_distro() {  # fixture id version family pkg autoupdate firewall ssh_service needs_epel
  detect_distro "$ROOT/tests/fixtures/$1" >/dev/null
  assert_eq "$1: id" "$2" "$DISTRO_ID"
  assert_eq "$1: version" "$3" "$DISTRO_VERSION_ID"
  assert_eq "$1: family" "$4" "$DISTRO_FAMILY"
  assert_eq "$1: pkg mgr" "$5" "$PKG_MGR"
  assert_eq "$1: autoupdate pkg" "$6" "$AUTOUPDATE_PKG"
  assert_eq "$1: firewall pkg" "$7" "$FIREWALL_PKG"
  assert_eq "$1: ssh service" "$8" "$SSH_SERVICE"
  assert_eq "$1: needs epel" "$9" "$NEEDS_EPEL"
}
check_distro os-release-ubuntu-2604 ubuntu 26.04 debian apt-get unattended-upgrades ufw ssh 0
check_distro os-release-ubuntu-2404 ubuntu 24.04 debian apt-get unattended-upgrades ufw ssh 0
check_distro os-release-debian-13 debian 13 debian apt-get unattended-upgrades ufw ssh 0
check_distro os-release-debian-12 debian 12 debian apt-get unattended-upgrades ufw ssh 0
check_distro os-release-rocky-9 rocky 9.5 rhel dnf dnf-automatic firewalld sshd 1
check_distro os-release-alma-10 almalinux 10.0 rhel dnf dnf-automatic firewalld sshd 1
check_distro os-release-fedora-42 fedora 42 rhel dnf dnf-automatic firewalld sshd 0
assert_false "unsupported distro is rejected" detect_distro "$ROOT/tests/fixtures/os-release-arch"

# --- 2. SSH key handling -------------------------------------------------------
ssh-keygen -q -t ed25519 -N '' -f "$TEST_TMP/k" <<< y >/dev/null 2>&1 || ssh-keygen -q -t ed25519 -N '' -f "$TEST_TMP/k"
PUB="$(cat "$TEST_TMP/k.pub")"
assert_true "valid_public_key accepts a real key" valid_public_key "$PUB"
assert_false "valid_public_key rejects garbage" valid_public_key "not-a-key"
{ printf '%s\n' "$PUB"; echo 'garbage'; echo '# comment'; echo ''; printf '%s\n' "$PUB"; } > "$TEST_TMP/ak"
assert_eq "count_valid_keys counts only valid keys" 2 "$(count_valid_keys "$TEST_TMP/ak")"
assert_eq "count_valid_keys empty file" 0 "$(count_valid_keys "$TEST_TMP/missing")"

# --- 3. file helpers -----------------------------------------------------------
F="$TEST_TMP/demo.conf"
printf 'a=1\n' > "$F"
append_once "$F" 'b=2'
append_once "$F" 'b=2'
assert_eq "append_once is idempotent" 1 "$(grep -c '^b=2$' "$F")"
BACKUP_DIR=""; backup_init
write_file_atomic "$F" 'a=1' 'b=2' 'c=3'
assert_file_contains "write_file_atomic writes content" "$F" 'c=3'
assert_file_contains "backup kept a copy of the original" "$BACKUP_DIR/files$F" 'b=2'
assert_file_contains "manifest lists the file" "$BACKUP_DIR/MANIFEST.txt" "$F"
write_rollback_note
assert_true "rollback note written" test -f "$BACKUP_DIR/ROLLBACK.txt"

# --- 4. allow-list accumulation -------------------------------------------------
EXTRA_READWRITE_PATHS=""
append_allowed_path /opt/hermes
append_allowed_path /var/www/site
append_allowed_path /opt/hermes
assert_eq "allow paths accumulate without duplicates" "/opt/hermes /var/www/site" "$EXTRA_READWRITE_PATHS"

# --- 5. CLI surface -------------------------------------------------------------
assert_true "otto.sh --version runs" bash "$ROOT/otto.sh" --version
assert_true "otto.sh --help runs" bash "$ROOT/otto.sh" --help
assert_false "unknown CLI flag fails" bash "$ROOT/otto.sh" --definitely-not-a-flag
V="$(bash "$ROOT/otto.sh" --version)"
assert_file_contains "version string reported" <(printf '%s' "$V") "$OTTO_VERSION"

# --- 6. regression checks from code review -------------------------------------
# shellcheck disable=SC2016  # literal $bin match, not an expansion
assert_file_contains "fallback unit uses 'gateway run'" "$ROOT/lib/hermes.sh" 'ExecStart=$bin gateway run'
assert_false "no unprivileged system-scope restart" grep -q 'run_as .* gateway restart --system' "$ROOT/lib/webapp.sh"
# shellcheck disable=SC2016  # literal $bin in the grep pattern
_auth_line="$(grep -n '_webapp_nous_auth "\$bin"' "$ROOT/lib/webapp.sh" | tail -1 | cut -d: -f1)"
_reg_line="$(grep -n 'webapp register --public-url' "$ROOT/lib/webapp.sh" | head -1 | cut -d: -f1)"
if [ -n "$_auth_line" ] && [ -n "$_reg_line" ] && [ "$_auth_line" -lt "$_reg_line" ]; then
  pass "Nous OAuth runs before public-URL registration"
else
  fail "Nous OAuth runs before public-URL registration" "auth=$_auth_line register=$_reg_line"
fi
for doc in docs/ARCHITECTURE.md docs/SECURITY.md; do
  assert_file_contains "$doc names the real drop-in" "$ROOT/$doc" '90-otto-hardening.conf'
  assert_false "$doc has no stale 90-otto.conf" grep -q '90-otto\.conf' "$ROOT/$doc"
done
assert_file_contains "sandbox declares explicit-allow capabilities" "$ROOT/lib/hermes.sh" 'CapabilityBoundingSet='
assert_file_contains "sandbox uses strict ProtectSystem" "$ROOT/lib/hermes.sh" 'ProtectSystem=strict'
assert_file_contains "address families include AF_NETLINK" "$ROOT/lib/hermes.sh" 'AF_NETLINK'

# --- 7. documentation rendering guards -----------------------------------------
assert_false "README uses markdown badges, not raw HTML anchors" grep -q '^<a href=' "$ROOT/README.md"
assert_eq "README has five inline badges" 5 "$(grep -c '^\[!\[' "$ROOT/README.md")"
assert_file_contains "README has a markdown options table" "$ROOT/README.md" '| Option | What it does |'
assert_file_contains "README has a markdown distro table" "$ROOT/README.md" '| Distribution | Package | Firewall | Automatic updates | EPEL |'
if [ -z "$(awk '/^```/{f=!f; next} !f && /^\+---/{print FILENAME":"FNR}' "$ROOT/README.md" "$ROOT"/docs/*.md)" ]; then
  pass "no unfenced ASCII tables remain in docs"
else
  fail "no unfenced ASCII tables remain in docs" "found ASCII table lines outside a code fence"
fi
assert_file_contains "README documents the module table" "$ROOT/README.md" '| Module | What it does | Why it matters |'
for _m in audit deps harden hermes webapp import verify; do
  assert_file_contains "README defines module $_m" "$ROOT/README.md" "\`$_m\` |"
done
assert_file_contains "README explains options" "$ROOT/README.md" '| Option | What it does |'
assert_file_contains "help text lists module summaries" "$ROOT/otto.sh" 'Modules (in order; choose with --only / --skip):'
assert_file_contains "README options use plain code spans" "$ROOT/README.md" "| \`-y\`, \`--yes\` |"
assert_file_contains "README code examples use plain comments" "$ROOT/README.md" '# Dry run first: prints every action, changes nothing'
assert_file_contains "README spells out the tool name" "$ROOT/README.md" 'Installs the packages Hermes Otto Config depends on'
assert_file_contains "README code panels are boxed terminal panels" "$ROOT/README.md" '\boxed{\begin{array}{l}'
assert_false "README does not use the unsupported bbox macro" bash -c "grep -qF '\bbox' '$ROOT/README.md'"
assert_false "no plain bash fences remain in README" bash -c "grep -q '\`\`\`bash' '$ROOT/README.md'"
assert_file_contains "code comments use light grey" "$ROOT/README.md" '\color{#bbbbbb}{\texttt{\# Dry run first'
assert_file_contains "code commands use pastel green" "$ROOT/README.md" '\color{#a8ff60}{\texttt{curl}}'
assert_file_contains "code flags use pastel yellow" "$ROOT/README.md" '\color{#ffffb6}{\texttt{ -fsSL}}'
assert_file_contains "code URLs use pastel blue" "$ROOT/README.md" '\color{#96cbfe}{\texttt{ https://raw.githubusercontent.com'
assert_file_contains "code underscores are escaped for math" "$ROOT/README.md" '/root/.ssh/authorized\_keys'
assert_file_contains "code variables escape the dollar sign" "$ROOT/README.md" "\"\\\$BACKUP\\_DIR"
assert_false "README has no color-key legend" bash -c "grep -q 'Color key' '$ROOT/README.md'"
assert_false "README does not name the retro theme" bash -c "grep -qi 'retro legends' '$ROOT/README.md'"
assert_false "no colored-square emoji markers remain" bash -c "grep -nE '🟦|🟨|🟥|🟪|🟧|🟩|⬜' '$ROOT/README.md' | grep -q ."
assert_file_contains "README shows the ASCII module pipeline" "$ROOT/README.md" '| audit  | -> | deps |'
assert_file_contains "README banner ends with a terminal prompt" "$ROOT/README.md" 'user@vps ~ > sudo bash otto.sh --dry-run'
assert_false "no bare Otto in README prose" bash -c "grep -nE '(^|[^a-zA-Z])Otto([^a-zA-Z]|\$)' '$ROOT/README.md' | grep -v 'Hermes Otto' | grep -q ."

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || { printf 'Failed: %s\n' "${FAILED_NAMES[*]}" >&2; exit 1; }
