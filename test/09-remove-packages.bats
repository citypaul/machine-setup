#!/usr/bin/env bats
# tasks/remove-packages: explicit removal allowlist for Linux package managers (apt and pacman).
# Non-mutating: uname, dpkg, apt-get, pacman and sudo are stubs; nothing on the host is touched.
load helpers

setup() {
  fresh_home
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"
  export CALLS="$BATS_TEST_TMPDIR/calls" FAKE_SUDO=passwordless FAKE_SUDO_STATE="$BATS_TEST_TMPDIR/sudo-unlocked"
  : > "$CALLS"
  stub uname 'echo Linux'
  export PATH="$BIN:$FIXTURES/bin/sudo-fake:/usr/bin:/bin"
}
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$BIN/$1"; chmod +x "$BIN/$1"; }

@test "on Arch-family Linux, --pacman removes only listed installed packages and respects --dry-run" {
  stub pacman 'case "$1" in
  -Q) case "$2" in cmatrix|sl) exit 0 ;; *) exit 1 ;; esac ;;
  -R) echo "pacman $*" >> "$CALLS"; exit 0 ;;
esac'
  # Dry run reports what would be removed and calls no pacman -R.
  run "$REPO_ROOT/tasks/remove-packages" --pacman "cmatrix absent-pkg" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"allowlist (pacman): cmatrix absent-pkg"* ]] || false
  [[ "$output" == *"would remove pacman cmatrix"* ]] || false
  [[ "$output" != *"would remove pacman absent-pkg"* ]] || false
  ! grep -q '^pacman -R' "$CALLS" || false

  # Real run removes cmatrix only; absent-pkg is skipped and undeclared sl is never touched.
  run "$REPO_ROOT/tasks/remove-packages" --pacman "cmatrix absent-pkg"
  [ "$status" -eq 0 ]
  grep -q -x 'pacman -R --noconfirm cmatrix' "$CALLS"
  ! grep -q 'absent-pkg' "$CALLS" || false
  ! grep -q 'sl' "$CALLS" || false
}

@test "on Arch-family Linux without dpkg, passing --apt alongside --pacman does not error" {
  stub pacman 'case "$1" in -Q) exit 1 ;; -R) echo "pacman $*" >> "$CALLS"; exit 0 ;; esac'
  # Ensure dpkg is not found in a minimal PATH on any host (even Ubuntu).
  local bare="$BATS_TEST_TMPDIR/no-dpkg"; mkdir -p "$bare"
  local tool path
  for tool in bash sh env dirname id printf sed grep find readlink tr; do
    path=$(type -P "$tool") && ln -s "$path" "$bare/$tool"
  done
  PATH="$BIN:$FIXTURES/bin/sudo-fake:$bare" run "$REPO_ROOT/tasks/remove-packages" --apt "cmatrix" --pacman "cmatrix"
  [ "$status" -eq 0 ]
  [[ "$output" == *"allowlist (apt): cmatrix"* ]] || false
  [[ "$output" == *"allowlist (pacman): cmatrix"* ]] || false
}
