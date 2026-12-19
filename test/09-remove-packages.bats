#!/usr/bin/env bats
load helpers

setup() {
  fresh_home
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"
  export FAKE_SUDO=passwordless FAKE_SUDO_STATE="$BATS_TEST_TMPDIR/sudo-unlocked"
  printf '#!/bin/sh\necho Linux\n' > "$BIN/uname"
  chmod +x "$BIN/uname"
}

@test "on Arch-family Linux without dpkg, passing --apt exits cleanly without errors" {
  local bare="$BATS_TEST_TMPDIR/no-dpkg"; mkdir -p "$bare"
  local tool path
  for tool in bash sh env dirname id printf sed grep find readlink tr; do
    path=$(type -P "$tool") && ln -s "$path" "$bare/$tool"
  done
  PATH="$BIN:$FIXTURES/bin/sudo-fake:$bare" run "$REPO_ROOT/tasks/remove-packages" --apt "cmatrix"
  [ "$status" -eq 0 ]
  [[ "$output" == *"allowlist (apt): cmatrix"* ]] || false
}
