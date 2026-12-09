#!/usr/bin/env bats
# Slice 5: AI tooling (plan.md §4.7). The public skills installer runs pinned to a reviewed release,
# herdr's agent integrations are installed, the CLIs come from the npm backend, and the settings
# merge keeps herdr's hook on a real machine. Runs after 10-bootstrap.bats.
load helpers

setup() {
  require_mutation
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
  cd "$HOME"
}

pinned_version() { sed -n -E 's/^claude_skills_version = "([^"]+)"$/\1/p' "$REPO_ROOT/mise.toml"; }

@test "the skills installer ran pinned to the declared release and left CLAUDE.md and the skills for Claude Code and Codex" {
  local v; v=$(pinned_version)
  [[ "$v" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || false
  [ -f "$HOME/.claude/CLAUDE.md" ]
  [ -d "$HOME/.claude/skills/tdd" ]
  [ -d "$HOME/.claude/skills/testing" ]
  # Codex reads skills from ~/.agents/skills, where the installer's --agent codex puts them.
  [ -d "$HOME/.agents/skills/tdd" ]
  [ -d "$HOME/.agents/skills/testing" ]
  [ "$(cat "$HOME/.claude/.machine-setup-skills-version")" = "$v" ]
}

@test "running the skills task again at the same pin does nothing" {
  run stdio_only bash -c "cd '$REPO_ROOT' && '$HOME/.local/bin/mise' run claude-skills"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already at"* ]] || false
}

@test "claude and codex CLIs resolve from the home directory via mise, not Homebrew" {
  run zsh -lc 'command -v claude && command -v codex'
  [ "$status" -eq 0 ]
  [[ "$output" == *"/.local/share/mise/"* ]] || false
}

@test "every declared npm CLI starts and reports its version" {
  # Resolving is not enough. Found on the Ubuntu VM: mise's npm installer skips install scripts it
  # was not told to allow, claude-code's places its native binary, and `claude` only printed an
  # error (ADR 0001 F-57).
  local cli out bad=()
  for cli in claude codex gemini task-master agent-browser pi td; do
    out=$(stdio_only zsh -lc "$cli --version" </dev/null 2>&1 | tail -1)
    [[ "$out" =~ [0-9]+\.[0-9]+\.[0-9]+ ]] || bad+=("$cli: $out")
  done
  [ "${#bad[@]}" -eq 0 ] || { printf '%s\n' "${bad[@]}"; return 1; }
}

@test "herdr is installed and its Claude Code integration is in place" {
  run zsh -lc 'command -v herdr'
  [ "$status" -eq 0 ]
  run stdio_only zsh -lc 'herdr integration status'
  [ "$status" -eq 0 ]
  [[ "$output" == *claude* ]] || false
}

@test "the settings merge kept herdr's hook alongside ours on a real machine" {
  jq -e '[.hooks.SessionStart[]?.hooks[]?.command] | any(test("herdr"))' "$HOME/.claude/settings.json"
  jq -e '[.hooks.PostToolUse[]?.hooks[]?.command] | any(test("prettier"))' "$HOME/.claude/settings.json"
}

@test "OpenCode configuration was installed" {
  [ -d "$HOME/.config/opencode" ]
}

@test "omp (Oh My Pi) is a mise tool from its GitHub releases and runs on this OS" {
  run zsh -lc 'command -v omp'
  [ "$status" -eq 0 ]
  [[ "$output" == *"/mise/"* ]] || false
  run perl -e 'alarm shift; exec @ARGV' 30 zsh -lc 'omp --version'
  [ "$status" -eq 0 ]
}

@test "agy runs outside the checkout from mise with self-updates disabled" {
  run zsh -lc 'command -v agy'
  [ "$status" -eq 0 ]
  [[ "$output" == *"/.local/share/mise/"* ]] || false
  run perl -e 'alarm shift; exec @ARGV' 30 zsh -lc 'agy --version'
  [ "$status" -eq 0 ]
  [[ "$output" =~ [0-9]+\.[0-9]+\.[0-9]+ ]] || false
  run "$HOME/.local/bin/mise" exec -- printenv AGY_CLI_DISABLE_AUTO_UPDATE
  [ "$status" -eq 0 ]
  [ "$output" = true ]
}

# Claude Code's own updater runs `npm install -g`, which puts a second copy in node's bin directory,
# ahead of mise's on PATH; with npm's ignore-scripts set, that copy has no native binary and
# `claude` stops starting (seen on the MacBook Pro, 2026-11-25).
@test "claude runs from mise with self-updates disabled" {
  run "$HOME/.local/bin/mise" which claude
  [ "$status" -eq 0 ]
  [[ "$output" == *"/installs/npm-anthropic-ai-claude-code/"* ]] || false
  run "$HOME/.local/bin/mise" exec -- printenv DISABLE_AUTOUPDATER
  [ "$status" -eq 0 ]
  [ "$output" = 1 ]
}
