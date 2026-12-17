#!/usr/bin/env bats
# Drift repair: deleting a managed file or a declared package is reported by status and repaired
# by the next converge without upgrading anything. Runs after 10-bootstrap.bats.
load helpers

setup() {
  require_mutation
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
}

converge() { "$REPO_ROOT/bootstrap.sh" --dir "$REPO_ROOT" --yes >/dev/null; }

@test "a deleted managed dotfile is drift and converge restores it" {
  rm "$HOME/.zshrc"
  ! converged || false
  converge
  [ "$(readlink "$HOME/.zshrc")" = "$REPO_ROOT/dotfiles/zsh/.zshrc" ]
  converged
}

@test "a removed declared package is drift and converge reinstalls it" {
  pkg_remove tree
  ! converged || false
  converge
  pkg_installed tree
  converged
}
