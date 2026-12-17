#!/usr/bin/env bats
# Debian-family Linux desktop packages (plan D7, ADR 0001 D-30, D-31, D-39): vendors' apt
# repositories, Alacritty from Ubuntu, Ghostty from ghostty-ubuntu builds, and Flatpak Obsidian.
load helpers

setup() {
  require_mutation
  skip_unless_debian
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
  grep -q '^roles = ".*desktop' "$REPO_ROOT/mise.local.toml" || skip "desktop role not selected on this machine"
  cd "$HOME"
}

@test "1Password, VS Code and Brave come from their vendors' apt repositories" {
  run zsh -lc 'command -v code brave-browser op'
  [ "$status" -eq 0 ]
  apt-cache policy code | grep -q 'packages.microsoft.com'
  apt-cache policy 1password-cli | grep -q 'downloads.1password.com'
  apt-cache policy brave-browser | grep -q 'brave-browser-apt-release'
  if [ "$(uname -m)" = x86_64 ]; then
    run zsh -lc 'command -v 1password'
    [ "$status" -eq 0 ]
  else
    ! dpkg -s 1password >/dev/null 2>&1 || false   # no arm64 build of the desktop app (D-30)
  fi
}

@test "Cursor comes from its vendor's apt repository, configured once, and Firefox is installed (D-39)" {
  run zsh -lc 'command -v cursor firefox'
  [ "$status" -eq 0 ]
  apt-cache policy cursor | grep -q 'downloads.cursor.com'
  [ -f /etc/apt/sources.list.d/cursor.list ]
  [ ! -e /etc/apt/sources.list.d/cursor.sources ]   # the package's own source would conflict with the declared one
  dpkg -s firefox >/dev/null 2>&1
  run as_root apt-get update
  [ "$status" -eq 0 ]
  [[ "$output" != *"Conflicting values"* ]] || false
  [[ "$output" != *"configured multiple times"* ]] || false
}

@test "Alacritty is installed from Ubuntu and Ghostty from the ghostty-ubuntu build for this release" {
  run zsh -lc 'command -v alacritty ghostty'
  [ "$status" -eq 0 ]
  dpkg -s ghostty >/dev/null 2>&1 || { echo "ghostty not installed: $(mise_in_checkout run ghostty-linux 2>&1 | tail -3)"; return 1; }
  run mise_in_checkout run ghostty-linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"already installed"* ]] || false
}

@test "Obsidian is installed as a per-user Flatpak from Flathub" {
  flatpak list --user --app --columns=application | grep -qx 'md.obsidian.Obsidian'
}
