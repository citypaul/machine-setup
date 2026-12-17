#!/usr/bin/env bats
# Gates 2 and 3: dotfile-group composition across env files and machine-file discovery.
# Also: personal-only apps never appear in a work selection; removal lists compose across layers.
# Non-mutating: reads the effective configuration with a fresh HOME.
load helpers

setup() {
  require_jq
  require_mise
  fresh_home
  CO="$BATS_TEST_TMPDIR/checkout"
  copy_checkout "$CO"
  select_envs "$CO" personal desktop personal-macbook >/dev/null
}

# Group roots deployed for an env selection, as space-separated basenames.
groups_for() {
  (cd "$CO" && mise -E "$1" dot status --json 2>/dev/null | jq -r '.files[] | select(.mode == "symlink-each") | .source | split("/") | last' | sort | tr '\n' ' ' | sed 's/ $//')
}

# Every package name the effective configuration declares for an env selection.
packages_for() {
  (cd "$CO" && mise -E "$1" bootstrap packages status --json 2>/dev/null | jq -r '.. | objects | select(has("package")) | .package' | sort -u)
}

@test "the machine file is loaded by its env name, also when mise is invoked from outside the checkout" {
  run mise -C "$CO" -E personal,desktop,machine-personal-macbook config ls
  [ "$status" -eq 0 ]
  [[ "$output" == *"mise/config.machine-personal-macbook.toml"* ]] || false
}

@test "the saved selection is honoured from inside the checkout" {
  run bash -c "cd '$CO' && '$(mise_bin)' config ls"
  [ "$status" -eq 0 ]
  [[ "$output" == *"mise/config.personal.toml"* ]] || false
  [[ "$output" == *"mise/config.desktop.toml"* ]] || false
  [[ "$output" == *"mise/config.machine-personal-macbook.toml"* ]] || false
}

@test "machine-personal-macbook deploys both the zsh and the ghostty groups" {
  [ "$(groups_for personal,desktop,machine-personal-macbook)" = "alacritty bin ghostty git gnupg herdr mise rex ssh tmux zellij zsh" ]
}

@test "the desktop role without a machine file still deploys zsh: group lists replace, so a role states the full list" {
  [ "$(groups_for personal,desktop)" = "alacritty bin ghostty git gnupg herdr mise rex ssh tmux zellij zsh" ]
}

@test "the work profile without roles deploys the base groups only (no ghostty, no rex)" {
  [ "$(groups_for work)" = "bin git gnupg herdr mise ssh tmux zellij zsh" ]
}

@test "every machine file yields a group list containing zsh, and bin, which carries the machine-setup command (D-48)" {
  local f env groups
  for f in "$CO"/mise/config.machine-*.toml; do
    env=$(basename "$f" .toml); env=${env#mise.}
    groups=$(groups_for "personal,$env")
    [[ " $groups " == *" zsh "* ]] || { echo "$env -> '$groups'"; return 1; }
    [[ " $groups " == *" bin "* ]] || { echo "$env has no bin group: '$groups'"; return 1; }
  done
  # A role states the full list too (lists replace), so the desktop role without a machine file has it.
  [[ " $(groups_for personal,desktop) " == *" bin "* ]] || false
  [[ " $(groups_for work) " == *" bin "* ]] || false
}

@test "a personal-only app is declared for personal and absent from work" {
  local app env=personal
  if is_macos; then
    app=spotify
  else
    app=cmatrix
    env="personal,personal-linux-$(linux_family)"
  fi
  packages_for "$env" | grep -qx "$app"
  ! packages_for work | grep -qx "$app" || false
}

@test "the removal allowlist composes across the profile and machine layers, and Arch uses native mise state = absent" {
  run bash -c "cd '$CO' && '$(mise_bin)' -E work,machine-personal-macbook run remove-packages --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" == *"spotify"* && "$output" == *"discord"* && "$output" == *"jellyfin"* ]] || false
  [[ "$output" == *"allowlist (apt): "*"cmatrix"* ]] || false
  grep -q '^"pacman:cmatrix" = { state = "absent" }' "$CO/mise/config.work-linux-arch.toml"
  run bash -c "cd '$CO' && '$(mise_bin)' -E personal,machine-personal-macbook run remove-packages --dry-run"
  [ "$status" -eq 0 ]
  [[ "$output" != *"spotify"* ]] || false
}

# Package keys declared in one layer file, e.g. brew-cask:spotify, apt:cmatrix, pacman:cmatrix.
declared_in() { sed -n -E 's/^"((brew|brew-cask|apt|pacman|mas):[^"]+)".*/\1/p' "$CO/$1"; }
name_of() { printf '%s' "$1" | cut -d: -f2-; }
removal_plan_for() { (cd "$CO" && mise -E "$1" run remove-packages --dry-run 2>/dev/null); }

@test "every package declared in the personal layer is absent from the work selection" {
  local work f key name
  work=$(packages_for work)
  for f in mise/config.personal.toml mise/config.personal-linux-debian.toml mise/config.personal-linux-arch.toml; do
    [ -n "$(declared_in "$f")" ]
    for key in $(declared_in "$f"); do
      name=$(name_of "$key")
      if grep -qx "$name" <<<"$work"; then echo "$name ($f) is declared for personal but present in work"; return 1; fi
    done
  done
}

@test "the work removal allowlist names every personal-only cask, so switching profile removes them" {
  local plan key name
  plan=$(removal_plan_for work,machine-personal-macbook)
  for key in $(declared_in mise/config.personal.toml | grep '^brew-cask:'); do
    name=$(name_of "$key")
    [[ "$plan" == *"$name"* ]] || { echo "$name is personal-only but not on the work removal allowlist"; return 1; }
  done
}

@test "the legacy unwanted packages stay on every profile's removal allowlist" {
  local env plan p
  for env in personal work; do
    plan=$(removal_plan_for "$env,machine-personal-macbook")
    for p in neofetch arc orbstack wezterm karabiner-elements; do
      [[ "$plan" == *"$p"* ]] || { echo "$p missing from the $env allowlist"; return 1; }
    done
  done
}

@test "work-only removals do not apply to the personal profile" {
  local plan; plan=$(removal_plan_for personal,machine-personal-macbook)
  [[ "$plan" != *"brave-browser"* ]] || false
  [[ "$plan" != *"protonvpn"* ]] || false
}

@test "the Linux base layer splits apt and pacman cleanly into family overlays" {
  ! grep -qE '^"(apt|pacman):' "$CO/mise/config.linux.toml" || false
  for want in zsh git curl ca-certificates jq tree build-essential pinentry-curses; do
    grep -q "^\"apt:$want\"" "$CO/mise/config.linux-debian.toml" || { echo "missing apt:$want"; return 1; }
  done
  for want in zsh git curl ca-certificates jq tree diffutils base-devel pinentry rex; do
    grep -q "^\"pacman:$want\"" "$CO/mise/config.linux-arch.toml" || { echo "missing pacman:$want"; return 1; }
  done
}

@test "the Debian-family Linux desktop overlay declares the GUI set from the vendors' repositories for both profiles (D7)" {
  skip_unless_debian
  local pk want
  pk=$(packages_for personal,desktop,desktop-linux,desktop-linux-debian)
  for want in code cursor firefox brave-browser alacritty docker-ce docker-compose-plugin flatpak 1password-cli md.obsidian.Obsidian; do
    grep -qx "$want" <<<"$pk" || { echo "missing $want"; return 1; }
  done
  # 1Password's desktop app exists for x86_64 only; its arm64 repository ships the CLI alone.
  if [ "$(uname -m)" = x86_64 ]; then grep -qx 1password <<<"$pk"; else ! grep -qx 1password <<<"$pk"; fi
  pk=$(packages_for work,desktop,desktop-linux,desktop-linux-debian)
  grep -qx code <<<"$pk"
  ! grep -qx spotify <<<"$pk" || false
}

@test "the Arch and Omarchy Linux desktop overlays declare native pacman packages for both profiles" {
  skip_unless_arch
  local pk want
  pk=$(packages_for personal,desktop,desktop-linux,desktop-linux-arch)
  for want in firefox alacritty ghostty docker docker-buildx docker-compose flatpak obsidian; do
    grep -qx "$want" <<<"$pk" || { echo "missing $want"; return 1; }
  done
  pk=$(packages_for personal,desktop,desktop-linux,desktop-linux-arch,desktop-linux-omarchy)
  for want in 1password 1password-cli visual-studio-code-bin cursor-bin brave-bin; do
    grep -qx "$want" <<<"$pk" || { echo "missing $want"; return 1; }
  done
  pk=$(packages_for work,desktop,desktop-linux,desktop-linux-arch,desktop-linux-omarchy)
  grep -qx visual-studio-code-bin <<<"$pk"
  ! grep -qx spotify <<<"$pk" || false
}

@test "Todoist's desktop app comes with the desktop role on both profiles: the cask on a Mac, the Flatpak on x86_64 Linux" {
  # Doist builds for x86_64 Linux only: its snap, which the Flathub package repackages, has no arm64 build.
  local pk want= suffix=""
  if is_linux; then suffix=",desktop-linux,desktop-linux-$(linux_family)"; fi
  case "$(uname -s)/$(uname -m)" in Darwin/*) want=todoist-app ;; Linux/x86_64) want=com.todoist.Todoist ;; esac
  for pk in "$(packages_for "personal,desktop$suffix")" "$(packages_for "work,desktop$suffix")"; do
    if [ -n "$want" ]; then grep -qx "$want" <<<"$pk"; else ! grep -qi todoist <<<"$pk" || false; fi
  done
}

@test "every vendor apt key vendored under files/ is an ASCII-armored public key, so mise can deploy it (F-29)" {
  local k
  for k in "$CO"/files/*.asc; do
    head -1 "$k" | grep -q -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' || { echo "$k is not armored"; return 1; }
  done
}

@test "the machine files: personal-macbook and the test VMs state the full desktop group list, the CI runners the base list" {
  [ "$(groups_for personal,desktop,machine-personal-macbook)" = "alacritty bin ghostty git gnupg herdr mise rex ssh tmux zellij zsh" ]
  run mise -C "$CO" -E personal,desktop,machine-personal-macbook config ls
  [[ "$output" == *"mise/config.machine-personal-macbook.toml"* ]] || false
  [ "$(groups_for personal,desktop,machine-vm)" = "alacritty bin ghostty git gnupg herdr mise rex ssh tmux zellij zsh" ]
  [ "$(groups_for personal,machine-ci)" = "bin git gnupg herdr mise ssh tmux zellij zsh" ]
}

@test "on the test VMs' Linux, Ghostty launches with software rendering; nowhere else is it overridden (F-50)" {
  # The VM's virtual GPU offers OpenGL 4.1 and Ghostty needs 4.3, so it closed its window at once.
  local entry='~/.local/share/applications/com.mitchellh.ghostty.desktop'
  run bash -c "cd '$CO' && '$(mise_bin)' -E personal,desktop,desktop-linux,machine-vm,machine-vm-linux dot status --json"
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e --arg t "$entry" '[.files[] | select(.target == $t)] | length == 1' >/dev/null
  grep -q 'Exec=env LIBGL_ALWAYS_SOFTWARE=1 ghostty' "$CO/mise/config.machine-vm-linux.toml"
  run bash -c "cd '$CO' && '$(mise_bin)' -E personal,desktop,desktop-linux,machine-personal-macbook dot status --json"
  [ "$status" -eq 0 ]
  printf '%s' "$output" | jq -e --arg t "$entry" '[.files[] | select(.target == $t)] | length == 0' >/dev/null
}

@test "Slack is a desktop-role cask, not an App Store app, so a Mac that is not signed in still gets it (D-38)" {
  grep -q '^"brew-cask:slack" = { os = "macos" }' "$CO/mise/config.desktop.toml"
  ! grep -q '^"mas:803453959"' "$CO/mise/config.appstore.toml" || false   # Slack's App Store id
}

# The Dock list a file declares, as comma-separated app names.
dock_of() { sed -n '/^\[bootstrap.macos.dock\]/,/^\]/p' "$CO/$1" | sed -n 's|.*/\([^/]*\)\.app",.*|\1|p' | tr '\n' ','; }

@test "the Dock leads with Slack, pins Rex before Alacritty, and pins Talat after FluidVoice (D-38)" {
  [[ "$(dock_of mise/config.desktop-macos.toml)" == "Slack,Fantastical,Rex,Alacritty,"* ]] || false
  [[ "$(dock_of mise/config.desktop-macos.toml)" == *",FluidVoice,Talat,Obsidian," ]] || false
  [[ "$(dock_of mise/config.machine-personal-macbook.toml)" == "Slack,Spotify,Fantastical,Rex,Alacritty,"* ]] || false
  [[ "$(dock_of mise/config.machine-personal-macbook.toml)" == *",FluidVoice,Talat,Obsidian," ]] || false
}

@test "Rex is declared across all three platforms, pinned on Debian, and keeps rex-repo-arch on Arch desktop" {
  grep -q '^"brew-cask:rex-app" = "latest"' "$CO/mise/config.macos.toml"
  grep -q '^"apt:rex" = "latest"' "$CO/mise/config.linux-debian.toml"
  grep -q 'pkgs.superlogical.com/rex/apt' "$CO/mise/config.linux-debian.toml"
  grep -q 'Pin-Priority: -1' "$CO/mise/config.linux-debian.toml"
  grep -q '^"pacman:rex" = "latest"' "$CO/mise/config.linux-arch.toml"
  grep -q 'pkgs.superlogical.com/rex/arch/stable/\$arch' "$CO/mise/config.linux-arch.toml"
  # Hooks replace per key across files (F-37): desktop-linux-arch must keep rex-repo-arch beside flathub.
  local base_hook desk_hook
  base_hook=$(sed -n '/^\[bootstrap.hooks\]/,/^$/p' "$CO/mise/config.linux-arch.toml" | grep '^pre-packages')
  desk_hook=$(sed -n '/^\[bootstrap.hooks\]/,/^$/p' "$CO/mise/config.desktop-linux-arch.toml" | grep '^pre-packages')
  [[ "$base_hook" == *'"mise run rex-repo-arch"'* ]] || false
  [[ "$desk_hook" == *'"mise run rex-repo-arch"'*'"mise run flathub"'* ]] || false
}

@test "on a desktop Mac, Talat is installed in the post-dotfiles hook, before the Dock phase, and the login shell is still set (D-38)" {
  # Hooks replace per key across files (F-37), so the overlay must restate the base's login-shell hook.
  local hook; hook=$(sed -n '/^\[bootstrap.hooks\]/,/^$/p' "$CO/mise/config.desktop-macos.toml" | grep '^post-dotfiles')
  [[ "$hook" == *'"mise run login-shell"'*'"mise run talat"'* ]] || false
  grep -q '^post-dotfiles = "mise run login-shell"' "$CO/mise.toml"   # the base hook the overlay restates
}

@test "after macOS preferences and the Dock list are written, the Dock is restarted so it shows them, as Finder is (F-63)" {
  # The Dock reads its pinned apps only when it starts; without a restart a fresh install keeps showing Apple's set.
  local hook; hook=$(sed -n '/^\[bootstrap.hooks\]/,/^$/p' "$CO/mise/config.macos.toml" | grep '^post-defaults')
  [[ "$hook" == *'"chflags nohidden ~/Library"'* ]] || false
  [[ "$hook" == *'"killall Finder || true"'* ]] || false
  [[ "$hook" == *'"killall Dock || true"'* ]] || false
  # Hooks replace per key across files (F-37): a second post-defaults elsewhere would drop these commands.
  [ "$(grep -l '^post-defaults' "$CO"/mise.toml "$CO"/mise/config.*.toml)" = "$CO/mise/config.macos.toml" ]
}

@test "Cursor's own package never adds a second apt source: the pre-packages hook answers its question first (D-39)" {
  # Cursor's package would write cursor.sources with another key path beside the declared cursor.list,
  # and apt refuses a repository configured twice with different Signed-By values.
  local hook; hook=$(sed -n '/^\[bootstrap.hooks\]/,/^$/p' "$CO/mise/config.desktop-linux-debian.toml" | grep '^pre-packages')
  [[ "$hook" == *'"mise run flathub"'* ]] || false
  [[ "$hook" == *'"mise run cursor-repo"'* ]] || false
  grep -q 'cursor/add-cursor-repo boolean false' "$CO/tasks/cursor-repo"
  grep -q 'signed-by=/etc/apt/keyrings/cursor.asc' "$CO/mise/config.desktop-linux-debian.toml"
}

@test "every file a layer installs by relative path exists: mise resolves the path from the layer file's own folder" {
  # Found after the layers moved into mise/ (D-45): `source = "files/x"` then meant mise/files/x, which
  # does not exist, and a desktop Mac's converge stopped on the iTerm2 profile. CI selects no such layer.
  local f src bad=()
  for f in "$CO"/mise.toml "$CO"/mise/config.*.toml; do
    while IFS= read -r src; do
      [ -e "$(dirname "$f")/$src" ] || bad+=("${f#"$CO"/}: $src")
    done < <(sed -n -E 's/^source = "([^"~\/][^"]*)"$/\1/p' "$f")
  done
  [ ${#bad[@]} -eq 0 ] || { printf 'missing source: %s\n' "${bad[@]}"; return 1; }
}
