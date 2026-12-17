#!/usr/bin/env bats
# Gates 1 (pre-existing Homebrew state), 5 (representative casks) and 6 (settings merge) on a real
# machine, plus the first converge. MUTATING: runs bootstrap.sh in place against this checkout.
load helpers

setup() { require_mutation; }

@test "arrange pre-existing state: an undeclared package and, where Homebrew exists, a Homebrew-owned declared cask" {
  if is_macos; then
    command -v brew >/dev/null 2>&1 || skip "no Homebrew on this Mac yet (clean machine): bootstrap installs it"
    pkg_install hello
    [ -d /Applications/Ghostty.app ] || brew install --cask ghostty
    stat -f %m /Applications/Ghostty.app > "$BATS_RUN_TMPDIR/ghostty.mtime"
  else
    pkg_install sl
    pkg_installed sl
  fi
  # Markers live in the run-wide tmpdir so later test files (40-removal) can read them too.
  : > "$BATS_RUN_TMPDIR/arranged"
}

@test "bootstrap sets up a fresh machine: mise installed, groups linked, packages present, state converged" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$REPO_ROOT" --profile personal --machine "${MACHINE_SETUP_TEST_MACHINE:-vm}" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"envs="*"personal,"*"machine-${MACHINE_SETUP_TEST_MACHINE:-vm}"* ]] || false   # roles may be carried over from an earlier selection
  [ -x "$HOME/.local/bin/mise" ]
  [ "$(readlink "$HOME/.zshrc")" = "$REPO_ROOT/dotfiles/zsh/.zshrc" ]
  [ "$(readlink "$HOME/.tmux.conf")" = "$REPO_ROOT/dotfiles/tmux/.tmux.conf" ]   # a group every machine list has
  # The machine-setup command arrives with the first install and runs from another directory (D-48).
  [ "$(readlink "$HOME/.local/bin/machine-setup")" = "$REPO_ROOT/dotfiles/bin/.local/bin/machine-setup" ]
  run bash -c 'cd / && "$HOME/.local/bin/machine-setup" --version'
  [ "$status" -eq 0 ]
  [[ "$output" == "machine-setup "* ]] || false
  if [ "${MACHINE_SETUP_TEST_MACHINE:-vm}" != ci ]; then   # the ci machine has no desktop groups (D-33)
    [ "$(readlink "$HOME/.config/ghostty/config")" = "$REPO_ROOT/dotfiles/ghostty/.config/ghostty/config" ]
  fi
  run mise_in_checkout bootstrap status --missing
  [ "$status" -eq 0 ]
}

@test "the base CLI tools are installed in the Homebrew prefix" {
  local prefix tool
  if is_macos; then prefix=/opt/homebrew; else prefix=/home/linuxbrew/.linuxbrew; fi
  for tool in rg fzf eza bat jq fd gh lazygit starship zoxide tmux tailcat; do
    [ -x "$prefix/bin/$tool" ] || { echo "missing $prefix/bin/$tool"; return 1; }
  done
}

@test "the representative casks are installed (macOS)" {
  skip_unless_macos
  local app
  for app in 1Password Ghostty Rex "Visual Studio Code"; do
    [ -d "/Applications/$app.app" ] || { echo "missing /Applications/$app.app"; return 1; }
  done
  [ -x /opt/homebrew/bin/code ]
  [ -x /opt/homebrew/bin/rex ]
}

@test "Rex is installed on every machine (cask on macOS, Superlogical repo on Linux)" {
  run zsh -lc 'command -v rex && (rex version || rex --version)'
  [ "$status" -eq 0 ]
  if is_debian; then
    apt-cache policy rex | grep -q 'pkgs.superlogical.com'
  elif is_arch; then
    pacman -Q rex >/dev/null
  fi
}

@test "a Homebrew-owned declared cask was counted as installed and left untouched (macOS)" {
  skip_unless_macos
  [ -f "$BATS_RUN_TMPDIR/ghostty.mtime" ] || skip "no pre-existing Homebrew state on this machine"
  [ "$(stat -f %m /Applications/Ghostty.app)" = "$(cat "$BATS_RUN_TMPDIR/ghostty.mtime")" ]
  run bash -c "cd '$REPO_ROOT' && '$HOME/.local/bin/mise' bootstrap packages status --json | jq -r '.\"brew-cask\".packages[] | select(.package==\"ghostty\") | .state'"
  [ "$output" = "installed" ]
}

@test "undeclared software survives bootstrap" {
  # Bootstrap installs Homebrew on a clean Mac, so "brew exists now" says nothing about whether
  # the arrange step ran; the marker does.
  [ -f "$BATS_RUN_TMPDIR/arranged" ] || skip "no pre-existing state was arranged on this machine"
  if is_macos; then pkg_installed hello; else pkg_installed sl; fi
}

@test "the personal-only app is installed" {
  if is_macos; then [ -d /Applications/Spotify.app ]; else pkg_installed cmatrix; fi
}

@test "~/.claude/settings.json carries the repo settings" {
  jq -e '.model == "opus"' "$HOME/.claude/settings.json"
}

@test "running bootstrap again without flags reuses the selection and changes nothing" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$REPO_ROOT" --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"envs="*"personal,"*"machine-${MACHINE_SETUP_TEST_MACHINE:-vm}"* ]] || false   # roles may be carried over from an earlier selection
  run mise_in_checkout bootstrap status --missing
  [ "$status" -eq 0 ]
}
