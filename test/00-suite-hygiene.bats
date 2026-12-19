#!/usr/bin/env bats
load helpers

@test "every [[ ]] and ! assertion in the suite is enforced with || false" {
  run grep -nE '^[[:space:]]*(\[\[.*\]\]|! .*)([[:space:]]+#.*)?$' "$REPO_ROOT"/test/*.bats
  unguarded=$(printf '%s\n' "$output" | grep -v '||' || true)
  [ -z "$unguarded" ] || { echo "unenforced assertions:"; echo "$unguarded"; return 1; }
}
