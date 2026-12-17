#!/usr/bin/env bats
# Slice 8: shared Linux desktop invariants (plan D7), common to both Debian-family and Arch-family
# Linux. Distro-specific package assertions live in 91-linux-desktop-debian.bats and
# 91-linux-desktop-arch.bats. Runs after 60-conquer.bats, which adds the desktop role on the VMs.
load helpers

setup() {
  require_mutation
  skip_unless_linux
  [ -x "$HOME/.local/bin/mise" ] || skip "bootstrap has not run on this machine"
  grep -q '^roles = ".*desktop' "$REPO_ROOT/mise.local.toml" || skip "desktop role not selected on this machine"
  cd "$HOME"
}

@test "Ghostty accepts its configuration: no error dialog when it opens (F-61)" {
  # The theme was named `tokyonight`; the file is `TokyoNight`. A Mac's file system ignores case, so it
  # only failed here, where Ghostty opened on a "Configuration Errors" dialog.
  run zsh -lc 'ghostty +validate-config'
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

@test "the terminals use the Linux font sizes, which look like the Mac's (Linux counts 96 dots per inch, macOS 72)" {
  # Paul's first run by hand: the Mac sizes made the Ubuntu VM's terminals a third larger (ADR 0001 F-58).
  run zsh -lc 'ghostty +show-config'
  [ "$status" -eq 0 ]
  grep -q -x 'font-size = 13.5' <<<"$output"
  [ "$(sed -n 's/^size = //p' "$HOME/.config/alacritty/font-size.toml")" = 14 ]
  ! grep -q -E '^[[:space:]]*size[[:space:]]*=' "$HOME/.alacritty.toml" || false   # the import must win
}

@test "Docker Engine is installed, its daemon runs where systemd does, and the user is in the docker group" {
  run zsh -lc 'command -v docker'
  [ "$status" -eq 0 ]
  docker compose version >/dev/null
  getent group docker | grep -q "\b$(id -un)\b"
  if [ -d /run/systemd/system ]; then
    [ "$(systemctl is-active docker)" = active ]
  fi
}

@test "Flathub user remote is configured, and on x86_64 Todoist is installed as a per-user Flatpak" {
  flatpak remotes --user | grep -q flathub
  if [ "$(uname -m)" = x86_64 ]; then
    flatpak list --user --app --columns=application | grep -qx 'com.todoist.Todoist'
  else
    ! flatpak list --user --app --columns=application | grep -qx 'com.todoist.Todoist' || false   # no arm64 build
  fi
}

@test "the converged Linux desktop reports no drift" {
  run mise_in_checkout bootstrap status --missing
  [ "$status" -eq 0 ]
}

@test "the Herdr app is installed with a launcher entry, beside the herdr CLI" {
  [ -x "$HOME/.local/share/herdr-app/herdr-app" ]
  [ -x "$HOME/.local/bin/herdr-app" ]
  grep -q '^Exec=.*/herdr-app$' "$HOME/.local/share/applications/herdr-app.desktop"
  run zsh -lc 'command -v herdr'
  [ "$status" -eq 0 ]
  run mise_in_checkout run herdr-app
  [ "$status" -eq 0 ]
  [[ "$output" == *"already installed"* ]] || false
}
