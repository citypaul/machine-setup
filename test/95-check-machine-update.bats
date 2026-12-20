#!/usr/bin/env bats
load helpers

setup() {
  require_mutation
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
  cd "$HOME"
}

@test "check-machine passes on a converged machine (warnings allowed)" {
  run "$REPO_ROOT/tasks/check-machine"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK"*"drift"* ]] || false
  [[ "$output" == *"OK"*"login shell"* ]] || false
}

@test "update --dry-run on a converged machine leaves it converged" {
  run "$REPO_ROOT/tasks/update" --dry-run
  [ "$status" -eq 0 ]
  run "$REPO_ROOT/tasks/check-machine"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK"*"drift"* ]] || false
}
