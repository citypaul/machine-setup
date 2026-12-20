REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export REPO_ROOT
FIXTURES="$REPO_ROOT/test/fixtures"
BOOTSTRAP_MISE_BIN="$HOME/.local/bin/mise"

mise_bin() {
  if [ -n "${MISE_BIN:-}" ]; then printf '%s\n' "$MISE_BIN"; return 0; fi
  if [ -x "$BOOTSTRAP_MISE_BIN" ]; then printf '%s\n' "$BOOTSTRAP_MISE_BIN"; return 0; fi
  local found
  if found=$(type -P mise 2>/dev/null) && [ -n "$found" ]; then printf '%s\n' "$found"; return 0; fi
  return 1
}
mise() { "$(mise_bin)" "$@"; }
if [ -z "${MISE_BIN:-}" ] && found_mise=$(mise_bin); then export MISE_BIN="$found_mise"; fi

is_macos() { [ "$(uname -s)" = Darwin ]; }
is_linux() { [ "$(uname -s)" = Linux ]; }
linux_family() {
  is_linux || return 0
  local id='' id_like=''
  if [ -r /etc/os-release ]; then
    id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'")
    id_like=$(sed -n 's/^ID_LIKE=//p' /etc/os-release | tr -d "\"'")
  fi
  case " $id $id_like " in
    *" debian "*|*" ubuntu "*) echo debian ;;
    *" arch "*) echo arch ;;
    *) echo "${id:-unknown}" ;;
  esac
}
is_debian() { [ "$(linux_family)" = debian ]; }
is_arch() { [ "$(linux_family)" = arch ]; }
is_omarchy() {
  is_linux && [ -r /etc/os-release ] && [ "$(sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'")" = omarchy ]
}
skip_unless_macos() { is_macos || skip "macOS only"; }
skip_unless_linux() { is_linux || skip "Linux only"; }
skip_unless_debian() { is_debian || skip "Debian-family Linux only"; }
skip_unless_arch() { is_arch || skip "Arch-family Linux only"; }

as_root() { if [ "$(id -u)" = 0 ]; then "$@"; else sudo -n "$@"; fi; }

pkg_install() {
  if is_macos; then
    brew list "$1" >/dev/null 2>&1 || brew install "$1"
  elif is_arch; then
    as_root pacman -Sy --noconfirm --needed "$1" >/dev/null
  else
    as_root apt-get install -y "$1" >/dev/null
  fi
}

pkg_remove() {
  if is_macos; then
    brew uninstall "$1" >/dev/null 2>&1 || rm -rf "/opt/homebrew/Cellar/$1" "/opt/homebrew/opt/$1" "/opt/homebrew/bin/$1"
  elif is_arch; then
    as_root pacman -R --noconfirm "$1" >/dev/null
  else
    as_root apt-get remove -y "$1" >/dev/null
  fi
}

pkg_installed() {
  if is_macos; then
    [ -x "/opt/homebrew/bin/$1" ] || brew list "$1" >/dev/null 2>&1
  elif is_arch; then
    pacman -Q "$1" >/dev/null 2>&1
  else
    dpkg -s "$1" >/dev/null 2>&1
  fi
}

require_mutation() {
  [ "${MACHINE_SETUP_ALLOW_MUTATION:-}" = 1 ] || skip "set MACHINE_SETUP_ALLOW_MUTATION=1 on a disposable machine (CI runner or VM)"
}
require_mise() { mise_bin >/dev/null 2>&1 || skip "mise not installed; bootstrap installs it (set MISE_BIN for local runs)"; }
require_git() { command -v git >/dev/null 2>&1 || skip "git not installed yet; bootstrap installs it"; }
require_jq() { command -v jq >/dev/null 2>&1 || skip "jq not installed (test harness dependency)"; }

copy_checkout() {
  local dest="$1"
  mkdir -p "$dest"
  if { [ "$(uname -s)" != Darwin ] || xcode-select -p >/dev/null 2>&1; } && git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    (cd "$REPO_ROOT" && git ls-files -co --exclude-standard -z | tar cf - --null -T -) | tar xf - --no-same-owner -C "$dest"
  else
    (cd "$REPO_ROOT" && tar cf - --exclude=.git --exclude=.cache --exclude=.miserc.local.toml --exclude=mise.local.toml .) | tar xf - --no-same-owner -C "$dest"
  fi
}

fresh_home() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset MISE_ENV
  export MISE_YES=1
}

select_envs() {
  local roles=()
  [ "$3" != "-" ] && roles=(--role "$3")
  "$REPO_ROOT/bootstrap.sh" --dir "$1" --profile "$2" "${roles[@]}" --machine "$4" --select-only --yes
}

snapshot_tree() {
  local root="$1"
  (cd "$root" && find . -mindepth 1 \( -path ./.local -o -path ./.cache -o -path ./.config/mise \) -prune -o -print | sort | while IFS= read -r p; do
    if [ -L "$p" ]; then printf '%s link %s\n' "$p" "$(readlink "$p")"
    elif [ -d "$p" ]; then printf '%s dir -\n' "$p"
    else printf '%s file %s %s\n' "$p" "$(cksum < "$p" | cut -d' ' -f1)" "$(file_mode "$p")"
    fi
  done)
}

file_mode() {
  if [ "$(uname -s)" = Darwin ]; then stat -f '%Lp' "$1"; else stat -c '%a' "$1"; fi
}

stdio_only() { perl -e 'use POSIX (); POSIX::close($_) for 3 .. 1023; exec { $ARGV[0] } @ARGV or die "stdio_only: cannot run $ARGV[0]: $!\n"' "$@"; }
mise_in_checkout() { (cd "$REPO_ROOT" && stdio_only "$HOME/.local/bin/mise" "$@"); }

converged() {
  local table
  table=$(mise_in_checkout bootstrap status --missing 2>&1) && return 0
  printf '%s\n' "$table"
  return 1
}

env_list_of() { sed -n 's/^env = \[\(.*\)\]$/\1/p' "$1/.miserc.local.toml" | tr -d '" ' ; }
