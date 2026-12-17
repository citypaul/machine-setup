#!/usr/bin/env bats
# bootstrap.sh command-line contract: detection, validation, and the saved per-machine selection.
# Non-mutating: everything runs with --select-only against a private copy of the checkout.
load helpers

# Platform-specific env expansions that bootstrap.sh writes for the current host.
base_prefix() { if is_macos; then echo ""; else echo "linux-$(linux_family),"; fi; }
personal_envs() { if is_macos; then echo "personal"; else echo "personal,personal-linux-$(linux_family)"; fi; }
desktop_envs() {
  if is_macos; then echo "desktop,desktop-macos"
  elif is_omarchy; then echo "desktop,desktop-linux,desktop-linux-arch,desktop-linux-omarchy"
  else echo "desktop,desktop-linux,desktop-linux-$(linux_family)"; fi
}
conquer_envs() {
  if is_macos; then echo "conquer,conquer-macos"
  else echo "conquer,conquer-linux,conquer-linux-$(linux_family)"; fi
}

setup() {
  fresh_home
  CO="$BATS_TEST_TMPDIR/checkout"
  copy_checkout "$CO"
  # A full run unlocks sudo; tests use the fake, passwordless unless a test says otherwise, and
  # never the real one.
  export PATH="$FIXTURES/bin/op-unlocked:$FIXTURES/bin/sudo-fake:$PATH" FAKE_SUDO=passwordless
  export FAKE_SUDO_STATE="$BATS_TEST_TMPDIR/sudo-unlocked" CALL_LOG="$BATS_TEST_TMPDIR/calls"
  # A full run would update this machine's own packages (D-40); only the tests about that step, with
  # the task replaced by a logger, let it run.
  export MACHINE_SETUP_SKIP_SYSTEM_UPDATE=1
}

@test "an unsupported --os-family is rejected with exit 2 before anything is written" {
  skip_unless_linux
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --os-family rhel --profile work --machine personal-macbook --select-only --yes
  [ "$status" -eq 2 ]
  [[ "$output" == *"unsupported"* ]] || false
  [ ! -e "$CO/.miserc.local.toml" ]
  [ ! -e "$CO/mise.local.toml" ]
}

@test "--os-family is rejected on macOS, where there is no distro family" {
  skip_unless_macos
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --os-family debian --profile work --machine personal-macbook --select-only --yes
  [ "$status" -eq 2 ]
  [[ "$output" == *"--os-family"* ]] || false
}

@test "an unknown profile is rejected with exit 2" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile gaming --machine personal-macbook --select-only --yes
  [ "$status" -eq 2 ]
  [[ "$output" == *"profile"* ]] || false
  [ ! -e "$CO/.miserc.local.toml" ]
}

@test "a non-interactive run with no saved selection and no --profile fails with exit 2 and names the flag" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --machine personal-macbook --select-only --yes </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"--profile"* ]] || false
}

@test "a non-interactive run with no --machine fails with exit 2 and names the flag" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --select-only --yes </dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"--machine"* ]] || false
}

@test "--select-only records profile, roles, machine, dotfiles.root and the env list without running mise" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop --role conquer --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  local want; want="$(base_prefix)$(personal_envs),$(desktop_envs),$(conquer_envs),machine-personal-macbook"
  [[ "$output" == *"envs=$want"* ]] || false
  [ "$(env_list_of "$CO")" = "$want" ]
  grep -q '^profile = "personal"$' "$CO/mise.local.toml"
  grep -q '^roles = "desktop conquer"$' "$CO/mise.local.toml"
  grep -q '^machine = "personal-macbook"$' "$CO/mise.local.toml"
  grep -q "^dotfiles.root = \"$CO\"$" "$CO/mise.local.toml"
}

@test "roles may also be given as one comma-separated list" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop,conquer --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  [ "$(env_list_of "$CO")" = "$(base_prefix)$(personal_envs),$(desktop_envs),$(conquer_envs),machine-personal-macbook" ]
}

@test "the detected OS, family and architecture are printed" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile work --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  if is_macos; then
    [[ "$output" == *"os=macos"* ]] || false
  else
    [[ "$output" == *"os=linux"*"family=$(linux_family)"* ]] || false
  fi
  [[ "$output" == *"arch="* ]] || false
}

@test "re-running without flags reuses the saved selection" {
  "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop --machine personal-macbook --select-only --yes >/dev/null
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --select-only --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"envs=$(base_prefix)$(personal_envs),$(desktop_envs),machine-personal-macbook"* ]] || false
}

@test "changing only --profile keeps the saved roles and machine" {
  "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop --machine personal-macbook --select-only --yes >/dev/null
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile work --select-only --yes
  [ "$status" -eq 0 ]
  [ "$(env_list_of "$CO")" = "$(base_prefix)work,$(desktop_envs),machine-personal-macbook" ]
}

# A daemon started during a run (the 1Password CLI starts one when its cask generates completions)
# inherits every descriptor the run had. bats keeps its output pipe on fd 3 and on copies above 9,
# and waits for EOF on it, so a held descriptor hung the macOS CI job after its last test until the
# timeout (ADR 0001 F-41). mise and op must get stdio only; the tests hold fd 13 open to prove it.
prerequisites_present() {
  if is_macos; then xcode-select -p >/dev/null 2>&1 && [ -x /opt/homebrew/bin/brew ]
  else command -v git >/dev/null && command -v curl >/dev/null && [ -e /etc/ssl/certs/ca-certificates.crt ]; fi
}

@test "mise bootstrap runs with stdio only, so a daemon an installer starts cannot hold the caller's pipe open" {
  prerequisites_present || skip "prerequisites missing here; this test must not install them"
  { true >&3; } 2>/dev/null || skip "no descriptor 3 to leak in this harness"
  mkdir -p "$HOME/.local/bin"
  cp "$FIXTURES/bin/fd-probe/mise" "$HOME/.local/bin/mise"
  export FAKE_MISE_VERSION; FAKE_MISE_VERSION=$(sed -n 's/^MISE_PIN="v\([^"]*\)"$/\1/p' "$REPO_ROOT/bootstrap.sh")
  export FD_PROBE="$BATS_TEST_TMPDIR/fd-probe"
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine personal-macbook --yes 13>"$BATS_TEST_TMPDIR/held"
  [ "$status" -eq 0 ]
  [ "$(cat "$FD_PROBE")" = "open: none" ]
}

# launchd starts macOS processes, Terminal's shells among them, with a soft limit of 256 open files,
# and mise's npm installs failed with "Too many open files" under it on the macOS VM (ADR 0001 F-55).
# with_fake_mise; then `limits <ulimit commands>` runs bootstrap under them and prints the soft limit
# mise bootstrap started with.
with_fake_mise() {
  prerequisites_present || skip "prerequisites missing here; this test must not install them"
  mkdir -p "$HOME/.local/bin"
  cp "$FIXTURES/bin/fd-probe/mise" "$HOME/.local/bin/mise"
  export FAKE_MISE_VERSION; FAKE_MISE_VERSION=$(sed -n 's/^MISE_PIN="v\([^"]*\)"$/\1/p' "$REPO_ROOT/bootstrap.sh")
  export NOFILE_PROBE="$BATS_TEST_TMPDIR/nofile"
}
limits() {
  rm -f "$NOFILE_PROBE"
  sh -c "$1"' && exec "$@"' sh "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine personal-macbook --yes >/dev/null 2>&1 || return 1
  cat "$NOFILE_PROBE"
}

@test "bootstrap raises a low soft open-file limit to 10240 for mise, and never lowers a higher one" {
  with_fake_mise
  [ "$(limits 'ulimit -Sn 256')" = 10240 ]
  [ "$(limits 'ulimit -Sn 20000')" = 20000 ]
}

@test "bootstrap raises the soft open-file limit only as far as a hard limit below 10240" {
  with_fake_mise
  [ "$(limits 'ulimit -Sn 256 && ulimit -Hn 4096')" = 4096 ]
}

# A fresh machine needs root several times in one run: apt or softwareupdate, then Homebrew's
# installer, which with NONINTERACTIVE=1 only uses sudo that is already unlocked, then mise's system
# packages. The Command Line Tools install alone can outlast macOS's 5-minute sudo timestamp, so a
# full run unlocks sudo once, up front, and keeps it unlocked until it ends (ADR 0001 F-56).
full_run() { "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine personal-macbook --yes; }
line_of() { grep -n -x -m1 "$1" "$CALL_LOG" | cut -d: -f1; }
not_root() { [ "$(id -u)" != 0 ] || skip "as root, bootstrap never needs sudo"; }

@test "a full run asks for the sudo password once, up front, even with --yes, before mise installs anything" {
  not_root; with_fake_mise
  FAKE_SUDO=locked run full_run
  [ "$status" -eq 0 ]
  [ "$(grep -c -x 'sudo -v' "$CALL_LOG")" -eq 1 ]
  [ "$(line_of 'sudo -v')" -lt "$(line_of 'mise bootstrap')" ]
}

@test "sudo stays unlocked for the whole run, and nothing keeps it unlocked after the run ends" {
  not_root; with_fake_mise
  FAKE_SUDO=locked MACHINE_SETUP_SUDO_REFRESH=1 FAKE_MISE_SLEEP=3 run full_run
  [ "$status" -eq 0 ]
  refreshes=$(grep -c -x 'sudo -n -v' "$CALL_LOG" || true)
  [ "$refreshes" -ge 2 ]
  sleep 3
  [ "$(grep -c -x 'sudo -n -v' "$CALL_LOG" || true)" -eq "$refreshes" ]
}

@test "no sudo refresh is still on its way when the run ends: a slow one would land after it (the F-70 flake)" {
  # The refresher runs `sudo -n -v` as a child. Killing the refresher at exit left a child already
  # started to finish on its own, after bootstrap had returned: on a busy CI runner one more refresh
  # was logged after the run. Here every refresh takes 0.7 s to get going, so one is always in flight.
  not_root; with_fake_mise
  mkdir -p "$BATS_TEST_TMPDIR/slow"
  printf '#!/bin/sh\ncase "$*" in "-n -v") sleep 0.7 ;; esac\nexec "%s" "$@"\n' "$FIXTURES/bin/sudo-fake/sudo" > "$BATS_TEST_TMPDIR/slow/sudo"
  chmod +x "$BATS_TEST_TMPDIR/slow/sudo"
  PATH="$BATS_TEST_TMPDIR/slow:$PATH" FAKE_SUDO=locked MACHINE_SETUP_SUDO_REFRESH=0 FAKE_MISE_SLEEP=2 run full_run
  [ "$status" -eq 0 ]
  refreshes=$(grep -c -x 'sudo -n -v' "$CALL_LOG" || true)
  sleep 2
  [ "$(grep -c -x 'sudo -n -v' "$CALL_LOG" || true)" -eq "$refreshes" ]
}

@test "the repo's pin decides which mise is installed: MISE_VERSION in the environment does not" {
  # Every machine runs the version this checkout pins. The pin used to read MISE_VERSION first, so a
  # shell with that variable set installed another version.
  with_fake_mise
  MISE_VERSION=v0.0.1 run full_run
  [ "$status" -eq 0 ]
  [[ "$output" != *"installing mise"* ]] || false
}

@test "when sudo cannot ask for the password, the run stops before mise and says how to unlock it" {
  not_root; with_fake_mise
  FAKE_SUDO=noprompt run full_run
  [ "$status" -eq 1 ]
  [[ "$output" == *"sudo -v"* ]] || false
  ! grep -q -x 'mise bootstrap' "$CALL_LOG" || false
}

@test "with passwordless sudo nothing asks for a password and nothing keeps sudo unlocked" {
  with_fake_mise
  MACHINE_SETUP_SUDO_REFRESH=1 FAKE_MISE_SLEEP=2 run full_run
  [ "$status" -eq 0 ]
  ! grep -q -x -e 'sudo -v' -e 'sudo -n -v' "$CALL_LOG" || false
}

@test "--select-only never touches sudo" {
  FAKE_SUDO=locked run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  ! grep -q '^sudo' "$CALL_LOG" 2>/dev/null || false
}

# A first install updates the whole system once, before mise installs anything (ADR 0001 D-40); later
# runs converge without upgrading (D-35). The task itself is replaced by a logger here.
with_fake_system_update() {
  with_fake_mise
  printf '#!/bin/sh\necho "system-update $*" >> "$CALL_LOG"\nexit "${FAKE_SYSTEM_UPDATE_EXIT:-0}"\n' > "$CO/tasks/system-update"
  chmod +x "$CO/tasks/system-update"
  unset MACHINE_SETUP_SKIP_SYSTEM_UPDATE
  MARKER="$HOME/.local/state/machine-setup/system-updated"
}

@test "a first install updates the whole system once, before mise bootstrap, and later runs do not" {
  with_fake_system_update
  run full_run
  [ "$status" -eq 0 ]
  [ "$(line_of 'system-update ')" -lt "$(line_of 'mise bootstrap')" ]
  [ -f "$MARKER" ]
  run full_run
  [ "$status" -eq 0 ]
  [ "$(grep -c '^system-update' "$CALL_LOG")" -eq 1 ]
}

@test "a failed system update stops the first install before mise, and the next run tries it again" {
  with_fake_system_update
  FAKE_SYSTEM_UPDATE_EXIT=1 run full_run
  [ "$status" -eq 1 ]
  ! grep -q -x 'mise bootstrap' "$CALL_LOG" || false
  [ ! -e "$MARKER" ]
  run full_run
  [ "$status" -eq 0 ]
  [ "$(grep -c '^system-update' "$CALL_LOG")" -eq 2 ]
}

@test "--skip-system-update and MACHINE_SETUP_SKIP_SYSTEM_UPDATE=1 leave the system's own packages alone" {
  with_fake_system_update
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine personal-macbook --skip-system-update --yes
  [ "$status" -eq 0 ]
  MACHINE_SETUP_SKIP_SYSTEM_UPDATE=1 run full_run
  [ "$status" -eq 0 ]
  ! grep -q '^system-update' "$CALL_LOG" || false
  [ ! -e "$MARKER" ]   # skipping is not updating: a later run without the flag still updates once
}

@test "a value other than 0 or 1 for MACHINE_SETUP_SKIP_SYSTEM_UPDATE is refused before anything runs" {
  with_fake_system_update
  MACHINE_SETUP_SKIP_SYSTEM_UPDATE=yes run full_run
  [ "$status" -eq 2 ]
  [[ "$output" == *"MACHINE_SETUP_SKIP_SYSTEM_UPDATE"*"0 or 1"* ]] || false
  ! grep -q -e '^system-update' -e '^mise bootstrap' "$CALL_LOG" 2>/dev/null || false
}

@test "--select-only and --dry-run never update the system" {
  with_fake_system_update
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --dry-run --yes
  [ "$status" -eq 0 ]
  ! grep -q '^system-update' "$CALL_LOG" || false
  [ ! -e "$MARKER" ]
}

# A freshly booted Ubuntu runs unattended-upgrades, which holds the dpkg lock for minutes; the first
# rehearsal on a clean VM failed there at once, with a message about sudo's password (ADR 0001 F-60).
# A Linux machine without git or curl, on any host: uname, apt-get and sudo are stand-ins, and PATH has
# only the tools bootstrap needs before that step.
without_prerequisites() {
  BARE="$BATS_TEST_TMPDIR/bare"; mkdir -p "$BARE"
  local tool path
  for tool in sh sed tr id cut head dirname grep perl cat env true sleep; do
    path=$(type -P "$tool") && ln -s "$path" "$BARE/$tool"   # the file, not a shell builtin
  done
  printf '#!/bin/sh\necho Linux\n' > "$BARE/uname"
  printf '#!/bin/sh\necho "apt-get $*" >> "$CALL_LOG"\necho "E: Could not get lock /var/lib/dpkg/lock-frontend" >&2\nexit "${FAKE_APT_EXIT:-0}"\n' > "$BARE/apt-get"
  chmod +x "$BARE/uname" "$BARE/apt-get"
  ln -s "$FIXTURES/bin/sudo-fake/sudo" "$BARE/sudo"
}
bare_run() { PATH="$BARE" "$BARE/sh" "$REPO_ROOT/bootstrap.sh" --dir "$CO" --os-family debian --profile personal --machine personal-macbook --yes; }

@test "installing the prerequisites waits for another package manager to release the dpkg lock" {
  without_prerequisites
  FAKE_APT_EXIT=1 run bare_run
  grep -q '^apt-get .*DPkg::Lock::Timeout=[0-9][0-9]* .*update' "$CALL_LOG"
}

@test "apt-get update is tried again while another apt holds the package lists' lock" {
  # Found in the 2026-11-22 rehearsal: two minutes after boot Ubuntu's own daily apt-get update held
  # /var/lib/apt/lists/lock, which DPkg::Lock::Timeout does not wait for, and the install stopped at once.
  without_prerequisites
  cat > "$BARE/apt-get" <<'STUB'
#!/bin/sh
echo "apt-get $*" >> "$CALL_LOG"
case " $* " in *" update "*)
  if [ "$(grep -c '^apt-get .* update ' "$CALL_LOG")" -le 2 ]; then
    echo "E: Could not get lock /var/lib/apt/lists/lock. It is held by process 1555 (apt-get)" >&2; exit 100
  fi ;;
esac
exit 0
STUB
  MACHINE_SETUP_APT_RETRY=0 run bare_run
  [ "$(grep -c '^apt-get .* update ' "$CALL_LOG")" -eq 3 ]
  grep -q '^apt-get .* install .*git curl ca-certificates' "$CALL_LOG"
  [[ "$output" != *"apt-get update failed"* ]] || false
}

@test "when apt fails, bootstrap says apt failed and does not blame sudo's password" {
  not_root; without_prerequisites
  FAKE_APT_EXIT=1 run bare_run
  [ "$status" -eq 1 ]
  [[ "$output" == *"apt-get update failed"* ]] || false
  [[ "$output" != *"sudo needs a password"* ]] || false
}

@test "when sudo itself needs a password and cannot ask, bootstrap still says so" {
  not_root; without_prerequisites
  FAKE_SUDO=noprompt run bare_run
  [ "$status" -eq 1 ]
  [[ "$output" == *"sudo -v"* ]] || false
  ! grep -q '^apt-get' "$CALL_LOG" 2>/dev/null || false
}

@test "the 1Password sign-in check runs op with stdio only" {
  { true >&3; } 2>/dev/null || skip "no descriptor 3 to leak in this harness"
  sed -i.bak 's/^secret_envs = ".*"$/secret_envs = "conquer"/' "$CO/mise.toml"
  export PATH="$FIXTURES/bin/fd-probe:$PATH" FD_PROBE="$BATS_TEST_TMPDIR/fd-probe"
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role conquer --machine personal-macbook --select-only --yes 13>"$BATS_TEST_TMPDIR/held"
  [ "$status" -eq 0 ]
  [ "$(cat "$FD_PROBE")" = "open: none" ]
}

@test "a role's per-OS overlay file is selected right after the role when the checkout has one" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role conquer --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  [ "$(env_list_of "$CO")" = "$(base_prefix)$(personal_envs),$(conquer_envs),machine-personal-macbook" ]
}

# Simulate a Linux host with a custom /etc/os-release on any OS (macOS, Ubuntu or Arch).
with_fake_linux() {
  FAKE_BIN="$BATS_TEST_TMPDIR/fake-linux"; mkdir -p "$FAKE_BIN"
  printf '#!/bin/sh\ncase "${1:-}" in -m) echo aarch64 ;; *) echo Linux ;; esac\n' > "$FAKE_BIN/uname"
  chmod +x "$FAKE_BIN/uname"
  OS_REL="$BATS_TEST_TMPDIR/os-release"
  printf '%s\n' "$1" > "$OS_REL"
}

@test "Arch Linux is detected from /etc/os-release and selects the arch family overlays without omarchy" {
  with_fake_linux 'ID=arch'
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop,conquer --machine vm --select-only --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"os=linux family=arch arch=arm64"* ]] || false
  [[ "$output" != *"distro=omarchy"* ]] || false
  [ "$(env_list_of "$CO")" = "linux-arch,personal,personal-linux-arch,desktop,desktop-linux,desktop-linux-arch,conquer,conquer-linux,conquer-linux-arch,machine-vm,machine-vm-linux" ]
}

@test "Omarchy is detected as arch family with omarchy distro and selects desktop-linux-omarchy" {
  with_fake_linux $'ID=omarchy\nID_LIKE=arch'
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop,conquer --machine vm --select-only --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"os=linux family=arch distro=omarchy arch=arm64"* ]] || false
  [ "$(env_list_of "$CO")" = "linux-arch,personal,personal-linux-arch,desktop,desktop-linux,desktop-linux-arch,desktop-linux-omarchy,conquer,conquer-linux,conquer-linux-arch,machine-vm,machine-vm-linux" ]
}

@test "--os-family arch selects the arch overlays on an unrecognised derivative" {
  with_fake_linux 'ID=customlinux'
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --os-family arch --profile work --role conquer --machine ci --select-only --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"os=linux family=arch"* ]] || false
  [ "$(env_list_of "$CO")" = "linux-arch,work,conquer,conquer-linux,conquer-linux-arch,machine-ci" ]
}

@test "on Arch-family Linux, missing prerequisites are installed with pacman and failures do not blame sudo" {
  without_prerequisites
  printf '#!/bin/sh\necho "pacman $*" >> "$CALL_LOG"\nexit "${FAKE_PACMAN_EXIT:-0}"\n' > "$BARE/pacman"
  chmod +x "$BARE/pacman"
  FAKE_PACMAN_EXIT=1 run env PATH="$BARE" "$BARE/sh" "$REPO_ROOT/bootstrap.sh" --dir "$CO" --os-family arch --profile personal --machine vm --yes
  [ "$status" -eq 1 ]
  grep -q '^pacman -Sy --noconfirm --needed git curl ca-certificates$' "$CALL_LOG"
  [[ "$output" == *"pacman could not install"* ]] || false
  [[ "$output" != *"sudo needs a password"* ]] || false
}

@test "on Omarchy, pre-existing non-git ~/.config/nvim and colliding dotfiles (regular files and foreign symlinks) are backed up before mise bootstrap" {
  with_fake_linux $'ID=omarchy\nID_LIKE=arch'
  printf '#!/bin/sh\nexit 0\n' > "$FAKE_BIN/pacman"
  chmod +x "$FAKE_BIN/pacman"
  mkdir -p "$HOME/.local/bin" "$HOME/.config/nvim" "$HOME/.config/herdr" "$HOME/.config/ghostty" "$HOME/.gnupg" "$BATS_TEST_TMPDIR/omarchy-shipped"
  printf 'return {}\n' > "$HOME/.config/nvim/init.lua"
  printf 'omarchy herdr\n' > "$HOME/.config/herdr/config.toml"
  printf 'omarchy ghostty\n' > "$BATS_TEST_TMPDIR/omarchy-shipped/ghostty-config"
  ln -s "$BATS_TEST_TMPDIR/omarchy-shipped/ghostty-config" "$HOME/.config/ghostty/config"
  printf 'existing gpg conf\n' > "$HOME/.gnupg/gpg.conf"
  printf 'keep me\n' > "$HOME/.config/unrelated.conf"

  export FAKE_MISE_VERSION; FAKE_MISE_VERSION=$(sed -n 's/^MISE_PIN="v\([^"]*\)"$/\1/p' "$REPO_ROOT/bootstrap.sh")
  export FAKE_DOT_JSON="$BATS_TEST_TMPDIR/dot-status.json"
  cat > "$FAKE_DOT_JSON" <<JSON
{"files":[
  {"target":"~","source":"$CO/dotfiles/herdr","mode":"symlink-each"},
  {"target":"~","source":"$CO/dotfiles/ghostty","mode":"symlink-each"},
  {"target":"~","source":"$CO/dotfiles/gnupg","mode":"symlink-each"},
  {"target":"~/.gnupg/gpg.conf","source":"$CO/dotfiles/gnupg/.gnupg/gpg.conf","mode":"copy"}
]}
JSON
  cat > "$HOME/.local/bin/mise" <<'STUB'
#!/bin/sh
case "$1" in
  --version) echo "$FAKE_MISE_VERSION fake" ;;
  dot) cat "$FAKE_DOT_JSON" ;;
  bootstrap) echo "mise bootstrap $*" >> "$CALL_LOG" ;;
esac
exit 0
STUB
  chmod +x "$HOME/.local/bin/mise"

  # Dry run reports every collision (non-git repo, regular file, foreign symlink) and moves nothing.
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop --machine vm --dry-run --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"omarchy: dry run: would back up non-git directory $HOME/.config/nvim"* ]] || false
  [[ "$output" == *"omarchy: dry run: would back up pre-existing path $HOME/.config/herdr/config.toml"* ]] || false
  [[ "$output" == *"omarchy: dry run: would back up pre-existing path $HOME/.config/ghostty/config"* ]] || false
  [ -f "$HOME/.config/nvim/init.lua" ]
  [ -f "$HOME/.config/herdr/config.toml" ]
  [ -L "$HOME/.config/ghostty/config" ]
  [ ! -d "$HOME/.local/state/machine-setup/omarchy-backup" ]

  # Real run backs up the colliding repo, regular file and foreign symlink, leaving copy targets and unrelated files alone.
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --role desktop --machine vm --yes
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.config/nvim" ]
  [ ! -e "$HOME/.config/herdr/config.toml" ]
  [ ! -L "$HOME/.config/ghostty/config" ]
  [ -f "$HOME/.gnupg/gpg.conf" ]
  [ -f "$HOME/.config/unrelated.conf" ]
  local bak; bak=$(ls -d "$HOME/.local/state/machine-setup/omarchy-backup/"* | head -1)
  [ -f "$bak/.config/nvim/init.lua" ]
  grep -q 'omarchy herdr' "$bak/.config/herdr/config.toml"
  [ -L "$bak/.config/ghostty/config" ]
  [ ! -e "$bak/.gnupg/gpg.conf" ]

  # Converged state (git repo + symlinks into this checkout) is untouched on the next run.
  rm -rf "$HOME/.local/state/machine-setup/omarchy-backup"
  mkdir -p "$HOME/.config/nvim/.git" && printf 'nvchad\n' > "$HOME/.config/nvim/init.lua"
  ln -s "$CO/dotfiles/herdr/.config/herdr/config.toml" "$HOME/.config/herdr/config.toml"
  ln -s "$CO/dotfiles/ghostty/.config/ghostty/config" "$HOME/.config/ghostty/config"
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --yes
  [ "$status" -eq 0 ]
  [ -d "$HOME/.config/nvim/.git" ]
  [ -L "$HOME/.config/herdr/config.toml" ]
  [ -L "$HOME/.config/ghostty/config" ]
  [ ! -d "$HOME/.local/state/machine-setup/omarchy-backup" ]
}

@test "on non-Omarchy Linux, pre-existing files and non-git ~/.config/nvim are not moved by the Omarchy backup" {
  with_fake_linux 'ID=arch'
  printf '#!/bin/sh\nexit 0\n' > "$FAKE_BIN/pacman"
  chmod +x "$FAKE_BIN/pacman"
  mkdir -p "$HOME/.local/bin" "$HOME/.config/nvim" "$HOME/.config/herdr"
  printf 'custom\n' > "$HOME/.config/nvim/init.lua"
  printf 'custom\n' > "$HOME/.config/herdr/config.toml"
  cp "$FIXTURES/bin/mise-log/mise" "$HOME/.local/bin/mise"
  export FAKE_MISE_VERSION; FAKE_MISE_VERSION=$(sed -n 's/^MISE_PIN="v\([^"]*\)"$/\1/p' "$REPO_ROOT/bootstrap.sh")
  PATH="$FAKE_BIN:$PATH" MACHINE_SETUP_OS_RELEASE="$OS_REL" \
    run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile personal --machine vm --yes
  [ "$status" -eq 0 ]
  [ -f "$HOME/.config/nvim/init.lua" ]
  [ -f "$HOME/.config/herdr/config.toml" ]
  [ ! -d "$HOME/.local/state/machine-setup/omarchy-backup" ]
}

@test "--git-email is saved with the selection, kept by later runs, and dropped by an empty value" {
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --profile work --machine personal-macbook --select-only --yes
  [ "$status" -eq 0 ]
  ! grep -q '^git_email' "$CO/mise.local.toml" || false   # no override: the base default applies
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --git-email paul@example.com --select-only --yes
  [ "$status" -eq 0 ]
  grep -q '^git_email = "paul@example.com"$' "$CO/mise.local.toml"
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --select-only --yes
  [ "$status" -eq 0 ]
  grep -q '^git_email = "paul@example.com"$' "$CO/mise.local.toml"
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --git-email '' --select-only --yes
  [ "$status" -eq 0 ]
  ! grep -q '^git_email' "$CO/mise.local.toml" || false
  run "$REPO_ROOT/bootstrap.sh" --dir "$CO" --git-email 'a"b@example.com' --select-only --yes
  [ "$status" -eq 2 ]
}
