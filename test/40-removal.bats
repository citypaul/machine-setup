#!/usr/bin/env bats
load helpers

setup() {
  require_mutation
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
}

@test "switching to the work profile removes the personal apps and leaves undeclared software alone" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$REPO_ROOT" --profile work --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"envs="*"work,"*"machine-${MACHINE_SETUP_TEST_MACHINE:-vm}"* ]] || false
  if is_macos; then
    [ ! -d /Applications/Spotify.app ]
    [ -d /Applications/1Password.app ]
    [ -d /Applications/Ghostty.app ]
    [ -d "/Applications/Visual Studio Code.app" ]
  else
    ! pkg_installed cmatrix || false
  fi
  if [ -f "$BATS_RUN_TMPDIR/arranged" ]; then
    if is_macos; then pkg_installed hello; else pkg_installed sl; fi
  fi
  converged
}

@test "switching back to personal reinstalls the personal apps" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$REPO_ROOT" --profile personal --yes
  [ "$status" -eq 0 ]
  if is_macos; then [ -d /Applications/Spotify.app ]; else pkg_installed cmatrix; fi
  converged
}
