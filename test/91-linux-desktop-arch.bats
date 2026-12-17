#!/usr/bin/env bats
# Arch-family Linux desktop packages: native pacman packages from Arch's [extra] repository
# (Firefox, Alacritty, Ghostty, Obsidian) and, on Omarchy, GUI apps from [omarchy] (1Password,
# 1Password CLI, VS Code, Cursor, Brave).
load helpers

setup() {
  require_mutation
  skip_unless_arch
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
  grep -q '^roles = ".*desktop' "$REPO_ROOT/mise.local.toml" || skip "desktop role not selected on this machine"
  cd "$HOME"
}

@test "Firefox, Alacritty, Ghostty and Obsidian are installed via pacman from Arch repositories" {
  pacman -Q firefox alacritty ghostty obsidian >/dev/null
  run zsh -lc 'command -v firefox alacritty ghostty obsidian'
  [ "$status" -eq 0 ]
}

@test "on Omarchy, 1Password, VS Code, Cursor and Brave are installed from the [omarchy] repository" {
  is_omarchy || skip "Omarchy [omarchy] repository packages only"
  pacman -Q 1password 1password-cli visual-studio-code-bin cursor-bin brave-bin >/dev/null
  run zsh -lc 'command -v 1password op code cursor brave'
  [ "$status" -eq 0 ]
}
