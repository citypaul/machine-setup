#!/usr/bin/env bats
# Rex setup tasks: tasks/platform/rex-repo-arch (Arch pacman repo + key trust) and tasks/rex-server
# (Linux systemd user service). Non-mutating: PATH is isolated with stubs and fake sudo.
load helpers

setup() {
  fresh_home
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"
  BARE="$BATS_TEST_TMPDIR/bare"; mkdir -p "$BARE"
  local tool path
  for tool in bash sh env dirname id mktemp rm chmod awk grep tee sed tr cat mkdir install; do
    path=$(type -P "$tool") && ln -s "$path" "$BARE/$tool"
  done
  export CALLS="$BATS_TEST_TMPDIR/calls" FAKE_SUDO=passwordless FAKE_SUDO_STATE="$BATS_TEST_TMPDIR/sudo-unlocked"
  : > "$CALLS"
  stub uname 'echo "${FAKE_OS:-Linux}"'
  export PATH="$BIN:$FIXTURES/bin/sudo-fake:$BARE"
}
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$BIN/$1"; chmod +x "$BIN/$1"; }

@test "rex-repo-arch imports files/rex.asc, lsigns non-revoked primary keys only, adds Include once, and syncs pacman" {
  stub gpg 'cat <<EOF
pub:-:4096:1:AAA:1700000000:::u:::scESC::::::23::0:
fpr:::::::::1111222233334444555566667777888899990000:
sub:-:4096:1:BBB:1700000000::::::s::::::23:
fpr:::::::::SUBKEYFINGERPRINTMUSTBEIGNORED0000000000:
pub:r:4096:1:CCC:1600000000:::r:::scESC::::::23::0:
fpr:::::::::REVOKEDFINGERPRINTMUSTBEIGNORED000000000:
EOF'
  stub pacman-key 'echo "pacman-key $*" >> "$CALLS"; exit 0'
  stub pacman 'echo "pacman $*" >> "$CALLS"; exit 0'

  local pconf="$BATS_TEST_TMPDIR/pacman.conf" rconf="$BATS_TEST_TMPDIR/rex.d/rex.conf" trustdb="$BATS_TEST_TMPDIR/trustdb.gpg"
  printf '[options]\nArchitecture = auto\n' > "$pconf"

  # First run (missing trustdb & repo conf): initializes keyring, adds key, lsigns primary key, writes repo conf, appends Include, syncs.
  run bash "$REPO_ROOT/tasks/platform/rex-repo-arch" \
    --key "$REPO_ROOT/files/rex.asc" --pacman-conf "$pconf" --repo-conf "$rconf" --trustdb "$trustdb"
  [ "$status" -eq 0 ]
  grep -q -x 'pacman-key --init' "$CALLS"
  grep -q -x "pacman-key --add $REPO_ROOT/files/rex.asc" "$CALLS"
  grep -q -x 'pacman-key --lsign-key 1111222233334444555566667777888899990000' "$CALLS"
  ! grep -q 'SUBKEYFINGERPRINT' "$CALLS" || false
  ! grep -q 'REVOKEDFINGERPRINT' "$CALLS" || false
  [ -f "$rconf" ]
  grep -q -x '\[rex\]' "$rconf"
  grep -q -x 'Server = https://pkgs.superlogical.com/rex/arch/stable/\$arch' "$rconf"
  grep -q -x "Include = $rconf" "$pconf"
  grep -q -x 'pacman -Sy --noconfirm' "$CALLS"

  # Second run (trustdb, repo conf and Include already present): skips --init, preserves repo conf, does not duplicate Include.
  : > "$CALLS"
  : > "$trustdb"
  run bash "$REPO_ROOT/tasks/platform/rex-repo-arch" \
    --key "$REPO_ROOT/files/rex.asc" --pacman-conf "$pconf" --repo-conf "$rconf" --trustdb "$trustdb"
  [ "$status" -eq 0 ]
  ! grep -q -x 'pacman-key --init' "$CALLS" || false
  [[ "$output" != *"wrote $rconf"* ]] || false
  [ "$(grep -c -x "Include = $rconf" "$pconf")" -eq 1 ]
}

@test "rex-repo-arch skips on macOS" {
  FAKE_OS=Darwin run bash "$REPO_ROOT/tasks/platform/rex-repo-arch"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Linux only"* ]] || false
}

@test "rex-server skips on macOS and when no systemd user session is running" {
  FAKE_OS=Darwin run bash "$REPO_ROOT/tasks/rex-server"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Linux only"* ]] || false

  stub rex 'echo "rex $*" >> "$CALLS"; exit 0'
  stub systemctl 'exit 1'
  run bash "$REPO_ROOT/tasks/rex-server"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no systemd user session"* ]] || false
  ! grep -q '^rex ' "$CALLS" || false
}

@test "rex-server runs rex server install when systemd user session is up and rex is inactive, and is a no-op once active" {
  stub rex 'echo "rex $*" >> "$CALLS"; exit 0'
  stub systemctl 'case "$*" in
  "--user show-environment") exit 0 ;;
  "--user is-active rex") exit "${FAKE_REX_ACTIVE:-3}" ;;
esac'

  run bash "$REPO_ROOT/tasks/rex-server"
  [ "$status" -eq 0 ]
  grep -q -x 'rex server install' "$CALLS"

  : > "$CALLS"
  FAKE_REX_ACTIVE=0 run bash "$REPO_ROOT/tasks/rex-server"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already active"* ]] || false
  ! grep -q '^rex ' "$CALLS" || false
}
