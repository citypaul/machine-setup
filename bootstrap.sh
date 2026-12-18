#!/bin/sh
set -eu

MISE_PIN="v2026.11.12"
REPO_URL_DEFAULT="https://github.com/citypaul/machine-setup.git"
CHECKOUT_DEFAULT="${XDG_DATA_HOME:-$HOME/.local/share}/machine-setup"
SECRET_ENVS=''

APT_LOCK_WAIT_SECONDS=900
APT_LISTS_LOCK_RETRY_SECONDS="${MACHINE_SETUP_APT_RETRY:-10}"
CLT_POLL_INTERVAL_SECONDS=10
CLT_INSTALL_MARKER="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress"
HOMEBREW_BIN="/opt/homebrew/bin/brew"
OPEN_FILES_MIN_SOFT=10240
SUDO_REFRESH_INTERVAL_SECONDS="${MACHINE_SETUP_SUDO_REFRESH:-60}"

MISE="$HOME/.local/bin/mise"
SYSTEM_UPDATED="${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup/system-updated"
MIGRATED_MARK="${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup/migrated"

log() { printf 'machine-setup: %s\n' "$*"; }
die() { printf 'machine-setup: error: %s\n' "$1" >&2; exit "${2:-1}"; }
have() { command -v "$1" >/dev/null 2>&1; }

usage() {
  cat <<'USAGE'
usage: bootstrap.sh [--profile personal|work] [--role <role>]... [--machine <id>] [--os-family <family>]
                    [--git-email <addr>] [--dir <checkout>] [--repo <url>] [--ref <ref>]
                    [--skip-system-update] [--stow-dir <dir>]
                    [--select-only] [--dry-run] [--yes]

  --profile      personal or work; decides which apps and configs load
  --role         additive role, e.g. desktop, conquer (repeat the flag or separate with commas)
  --machine      explicit machine id; loads mise/config.machine-<id>.toml
  --os-family    Linux only: override the family read from /etc/os-release (supported: debian, arch)
  --git-email    git user.email on this machine (saved; later runs keep it; '' resets to the default)
  --dir          use this existing checkout instead of cloning
  --repo/--ref   where to clone from and what to check out (default: main of the public repo)
  --skip-system-update  on a first install, do not update the system's own packages first
  --stow-dir     the GNU Stow dir an existing home links into, taken over once (default: ~/.dotfiles)
  --select-only  write the per-machine selection and stop (no installs)
  --dry-run      show what mise would do and stop
  --yes          never ask a question; fail instead (sudo still asks for your password once)
USAGE
}

profile='' roles='' machine='' os_family_override='' checkout='' repo_url=$REPO_URL_DEFAULT ref=''
git_email='' git_email_set=0
select_only=0 dry_run=0 yes=0 skip_system_update=${MACHINE_SETUP_SKIP_SYSTEM_UPDATE:-0} stow_dir="$HOME/.dotfiles"
add_roles() { roles="$roles $(printf '%s' "$1" | tr ',' ' ')"; }
need_value() { [ $# -ge 2 ] || die "$1 needs a value" 2; }

parse_arguments() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --profile) need_value "$@"; profile=$2; shift 2 ;;
      --profile=*) profile=${1#*=}; shift ;;
      --role) need_value "$@"; add_roles "$2"; shift 2 ;;
      --role=*) add_roles "${1#*=}"; shift ;;
      --machine) need_value "$@"; machine=$2; shift 2 ;;
      --machine=*) machine=${1#*=}; shift ;;
      --os-family) need_value "$@"; os_family_override=$2; shift 2 ;;
      --os-family=*) os_family_override=${1#*=}; shift ;;
      --git-email) need_value "$@"; git_email=$2; git_email_set=1; shift 2 ;;
      --git-email=*) git_email=${1#*=}; git_email_set=1; shift ;;
      --dir) need_value "$@"; checkout=$2; shift 2 ;;
      --dir=*) checkout=${1#*=}; shift ;;
      --repo) need_value "$@"; repo_url=$2; shift 2 ;;
      --ref) need_value "$@"; ref=$2; shift 2 ;;
      --skip-system-update) skip_system_update=1; shift ;;
      --stow-dir) need_value "$@"; stow_dir=$2; shift 2 ;;
      --stow-dir=*) stow_dir=${1#*=}; shift ;;
      --select-only) select_only=1; shift ;;
      --dry-run) dry_run=1; shift ;;
      --yes|-y) yes=1; shift ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; die "unknown argument: $1" 2 ;;
    esac
  done
  roles=$(printf '%s' "$roles" | tr -s ' ' | sed 's/^ //; s/ $//')
  case "$git_email" in *\"*) die "--git-email: a double quote cannot be stored in mise.local.toml" 2 ;; esac
}

detect_host_platform() {
  os=$(uname -s)
  case "$os" in
    Darwin) os=macos ;;
    Linux) os=linux ;;
    *) die "unsupported operating system: $os" 2 ;;
  esac
  arch=$(uname -m)
  case "$arch" in
    arm64|aarch64) arch=arm64 ;;
    x86_64|amd64) arch=x64 ;;
  esac
  family=
  distro=
  if [ "$os" = linux ]; then
    id='' id_like=''
    os_release=${MACHINE_SETUP_OS_RELEASE:-/etc/os-release}
    if [ -r "$os_release" ]; then
      id=$(sed -n 's/^ID=//p' "$os_release" | tr -d "\"'")
      id_like=$(sed -n 's/^ID_LIKE=//p' "$os_release" | tr -d "\"'")
    fi
    case " $id $id_like " in
      *" debian "*|*" ubuntu "*) family=debian ;;
      *" fedora "*|*" rhel "*|*" centos "*) family=rhel ;;
      *" arch "*) family=arch ;;
      *" suse "*|*" opensuse "*) family=suse ;;
      *) family=${id:-unknown} ;;
    esac
    [ -z "$os_family_override" ] || family=$os_family_override
    case "$family" in
      debian|arch) ;;
      *) die "unsupported Linux family '$family' (supported: debian, arch; pass --os-family debian or --os-family arch for an odd derivative)" 2 ;;
    esac
    if [ "$family" = arch ] && [ "$id" = omarchy ]; then
      distro=omarchy
    fi
  else
    [ -z "$os_family_override" ] || die "--os-family only applies on Linux" 2
  fi
  log "os=$os${family:+ family=$family}${distro:+ distro=$distro} arch=$arch"
}

validate_inputs() {
  case "$profile" in
    ""|personal|work) ;;
    *) die "unknown profile '$profile' (expected personal or work)" 2 ;;
  esac
  for r in $roles; do
    case "$r" in
      *[!a-z0-9-]*) die "role names are lowercase words with dashes: '$r'" 2 ;;
    esac
  done
  case "$machine" in
    *[!a-zA-Z0-9-]*) die "machine ids are letters, digits and dashes: '$machine'" 2 ;;
  esac
  case "$skip_system_update" in
    0|1) ;;
    *) die "MACHINE_SETUP_SKIP_SYSTEM_UPDATE must be 0 or 1, not '$skip_system_update'" 2 ;;
  esac
}

as_root() {
  if [ "$(id -u)" = 0 ]; then "$@"
  elif [ "$interactive" = 1 ]; then sudo "$@"
  else
    sudo -n true 2>/dev/null || die "sudo needs a password and no terminal is attached; run 'sudo -v' first, then re-run"
    sudo -n "$@"
  fi
}

apt_update_waiting_for_lists_lock() {
  apt_waited=0
  while :; do
    apt_err=$(DEBIAN_FRONTEND=noninteractive as_root apt-get -o "DPkg::Lock::Timeout=$APT_LOCK_WAIT_SECONDS" update -qq 2>&1) && return 0
    printf '%s\n' "$apt_err" >&2
    case "$apt_err" in *"/var/lib/apt/lists/lock"*) ;; *) return 1 ;; esac
    [ "$apt_waited" -lt "$APT_LOCK_WAIT_SECONDS" ] || return 1
    log "another apt holds the package lists' lock; trying again in $APT_LISTS_LOCK_RETRY_SECONDS seconds"
    sleep "$APT_LISTS_LOCK_RETRY_SECONDS"
    apt_waited=$((apt_waited + APT_LISTS_LOCK_RETRY_SECONDS + 1))
  done
}

install_prereqs_debian() {
  have git && have curl && [ -e /etc/ssl/certs/ca-certificates.crt ] && return 0
  log "installing git, curl and CA certificates with apt"
  apt_update_waiting_for_lists_lock || die "apt-get update failed (its own message is above); fix that and re-run"
  DEBIAN_FRONTEND=noninteractive as_root apt-get -o "DPkg::Lock::Timeout=$APT_LOCK_WAIT_SECONDS" install -y -qq --no-install-recommends git curl ca-certificates \
    || die "apt-get could not install git, curl and ca-certificates (its own message is above); fix that and re-run"
}

install_prereqs_arch() {
  have git && have curl && [ -e /etc/ssl/certs/ca-certificates.crt ] && return 0
  log "installing git, curl and CA certificates with pacman"
  as_root pacman -Sy --noconfirm --needed git curl ca-certificates \
    || die "pacman could not install git, curl and ca-certificates (its own message is above); fix that and re-run"
}

install_clt_if_missing() {
  xcode-select -p >/dev/null 2>&1 && return 0
  log "installing the Xcode Command Line Tools"
  touch "$CLT_INSTALL_MARKER"
  label=$(softwareupdate -l 2>/dev/null | sed -n 's/^\* Label: \(Command Line Tools for Xcode.*\)$/\1/p' | sort | tail -1 || true)
  if [ -n "$label" ]; then as_root softwareupdate -i "$label" --verbose || true; fi
  rm -f "$CLT_INSTALL_MARKER"
  if ! xcode-select -p >/dev/null 2>&1; then
    xcode-select --install >/dev/null 2>&1 || true
    log "waiting for the Command Line Tools installer to finish (accept the dialog if one appeared)"
    while ! xcode-select -p >/dev/null 2>&1; do sleep "$CLT_POLL_INTERVAL_SECONDS"; done
  fi
}

install_homebrew_if_missing() {
  [ -x "$HOMEBREW_BIN" ] && return 0
  log "installing Homebrew (mise pours into the same prefix; brew stays available for uninstall and for you)"
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
}

install_prereqs_macos() {
  install_clt_if_missing
  install_homebrew_if_missing
}

install_prerequisites() {
  case "$os:$family" in
    linux:debian) install_prereqs_debian ;;
    linux:arch)   install_prereqs_arch ;;
    macos:*)      install_prereqs_macos ;;
  esac
}

install_pinned_mise() {
  want=${MISE_PIN#v}
  if [ -x "$MISE" ] && [ "$("$MISE" --version 2>/dev/null | cut -d' ' -f1)" = "$want" ]; then return 0; fi
  log "installing mise $MISE_PIN to $MISE"
  curl -fsSL https://mise.run | MISE_VERSION="$MISE_PIN" MISE_INSTALL_PATH="$MISE" sh >/dev/null
  "$MISE" --version >/dev/null
}

resolve_checkout() {
  if [ -n "$checkout" ]; then
    checkout=$(cd "$checkout" 2>/dev/null && pwd) || die "--dir $checkout does not exist" 2
    [ -f "$checkout/mise.toml" ] || die "$checkout is not a machine-setup checkout (no mise.toml)" 2
    return 0
  fi
  checkout=$CHECKOUT_DEFAULT
  if [ ! -d "$checkout/.git" ]; then
    log "cloning $repo_url into $checkout"
    mkdir -p "$(dirname "$checkout")"
    git clone --quiet "$repo_url" "$checkout"
    [ -z "$ref" ] || git -C "$checkout" checkout --quiet "$ref"
  fi
}

saved_var() { sed -n "s/^$1 = \"\(.*\)\"\$/\1/p" "$checkout/mise.local.toml" 2>/dev/null | head -1; }

load_saved_selection() {
  [ -n "$profile" ] || profile=$(saved_var profile)
  [ -n "$roles" ] || roles=$(saved_var roles)
  [ -n "$machine" ] || machine=$(saved_var machine)
  [ "$git_email_set" = 1 ] || git_email=$(saved_var git_email)
}

ask() {
  printf '%s: ' "$1"
  read -r reply
}

complete_selection() {
  if [ -z "$profile" ]; then
    [ "$interactive" = 1 ] || die "no saved selection and no --profile given (personal or work)" 2
    ask "Profile [personal/work]"; profile=$reply
    case "$profile" in personal|work) ;; *) die "unknown profile '$profile'" 2 ;; esac
  fi
  if [ -z "$machine" ]; then
    [ "$interactive" = 1 ] || die "no saved selection and no --machine given (an explicit id, e.g. personal-macbook)" 2
    ask "Machine id (e.g. personal-macbook)"; machine=$reply
    [ -n "$machine" ] || die "a machine id is required" 2
  fi
  if [ -z "$roles" ] && [ "$interactive" = 1 ] && [ -z "$(saved_var profile)" ]; then
    ask "Roles, space separated (e.g. desktop conquer), or empty"; roles=$reply
  fi
}

# shellcheck disable=SC2016
CLOSE_EXTRA_FDS_AND_EXEC='use POSIX (); POSIX::close($_) for 3 .. 1023; exec { $ARGV[0] } @ARGV or die "stdio_only: cannot run $ARGV[0]: $!\n"'
stdio_only() { perl -e "$CLOSE_EXTRA_FDS_AND_EXEC" "$@"; }

# shellcheck disable=SC3045
raise_open_files_limit() {
  soft=$(ulimit -Sn 2>/dev/null) || return 0
  [ "$soft" = unlimited ] || [ "$soft" -ge "$OPEN_FILES_MIN_SOFT" ] || ulimit -Sn "$OPEN_FILES_MIN_SOFT" 2>/dev/null || ulimit -Sn "$(ulimit -Hn)" 2>/dev/null || true
}

start_sudo_refresher() {
  # shellcheck disable=SC2016
  perl -e "$CLOSE_EXTRA_FDS_AND_EXEC" sh -c 'trap "exit 0" TERM; while kill -0 "$1" 2>/dev/null && sudo -n -v 2>/dev/null; do sleep "$2" & wait $!; done' \
    sh "$$" "$SUDO_REFRESH_INTERVAL_SECONDS" </dev/null >/dev/null 2>&1 &
  sudo_refresher=$!
  trap 'kill "$sudo_refresher" 2>/dev/null && wait "$sudo_refresher" 2>/dev/null || true' EXIT
}

unlock_sudo() {
  { [ "$(id -u)" != 0 ] && have sudo; } || return 0
  sudo -n true 2>/dev/null && return 0
  log "some steps need root: sudo asks for your password once, and it stays unlocked until this run ends"
  sudo -v || die "sudo needs your password and cannot ask for it here; run 'sudo -v' in this terminal, then re-run"
  start_sudo_refresher
}

system_update_once() {
  [ ! -f "$SYSTEM_UPDATED" ] || return 0
  if [ "$skip_system_update" != 0 ]; then
    log "not updating the system's own packages (--skip-system-update)"
    return 0
  fi
  log "first install: updating the system's own packages before installing anything (once; later runs never upgrade)"
  stdio_only "$checkout/tasks/system-update" \
    || die "the system update failed; fix what it reported and re-run, or pass --skip-system-update"
  mkdir -p "$(dirname "$SYSTEM_UPDATED")"
  date -u '+%Y-%m-%dT%H:%M:%SZ' > "$SYSTEM_UPDATED"
}

op_signed_in() { have op && stdio_only op whoami >/dev/null 2>&1; }

compute_envs() {
  envs=$profile
  skipped=
  for r in $roles; do
    case " $SECRET_ENVS " in
      *" $r "*)
        if op_signed_in; then envs="$envs,$r"; else skipped="$skipped $r"; fi ;;
      *) envs="$envs,$r" ;;
    esac
  done
  envs="$envs,machine-$machine"
  expanded=''
  if [ -n "$family" ] && [ -f "$checkout/mise/config.$os-$family.toml" ]; then
    expanded=",$os-$family"
  fi
  if [ -n "$distro" ] && [ -f "$checkout/mise/config.$os-$distro.toml" ]; then
    expanded="$expanded,$os-$distro"
  fi
  for e in $(printf '%s' "$envs" | tr ',' ' '); do
    expanded="$expanded,$e"
    [ -f "$checkout/mise/config.$e-$os.toml" ] && expanded="$expanded,$e-$os"
    if [ -n "$family" ] && [ -f "$checkout/mise/config.$e-$os-$family.toml" ]; then
      expanded="$expanded,$e-$os-$family"
    fi
    if [ -n "$distro" ] && [ -f "$checkout/mise/config.$e-$os-$distro.toml" ]; then
      expanded="$expanded,$e-$os-$distro"
    fi
  done
  envs=${expanded#,}
  if [ -n "$skipped" ]; then
    log "1Password is not signed in (op whoami failed); skipping env(s):$skipped. Run 'op signin' and re-run bootstrap to add them."
  fi
}

write_selection() {
  env_toml=$(printf '%s' "$envs" | sed 's/,/", "/g; s/^/"/; s/$/"/')
  printf 'env = [%s]\n' "$env_toml" > "$checkout/.miserc.local.toml"
  {
    echo "[vars]"
    echo "profile = \"$profile\""
    echo "roles = \"$roles\""
    echo "machine = \"$machine\""
    [ -z "$git_email" ] || echo "git_email = \"$git_email\""
    echo
    echo "[settings]"
    echo "dotfiles.root = \"$checkout\""
  } > "$checkout/mise.local.toml"
  log "selection saved in $checkout (profile=$profile roles='$roles' machine=$machine${git_email:+ git_email=$git_email})"
  log "envs=$envs"
}

stow_managed() {
  [ ! -e "$MIGRATED_MARK" ] && [ -d "$stow_dir" ] || return 1
  stow_real=$(cd "$stow_dir" && pwd -P) || return 1
  for link in "$HOME"/.[!.]* "$HOME"/.config/*; do
    [ -L "$link" ] || continue
    dest=$(readlink "$link")
    case "$dest" in /*) ;; *) dest="$(dirname "$link")/$dest" ;; esac
    dest_dir=$(cd "$(dirname "$dest")" 2>/dev/null && pwd -P) || continue
    case "$dest_dir/" in "$stow_real"/*) return 0 ;; esac
  done
  return 1
}

install_jq_debian() { DEBIAN_FRONTEND=noninteractive as_root apt-get install -y -qq --no-install-recommends jq; }
install_jq_arch()   { as_root pacman -Sy --noconfirm --needed jq; }

ensure_jq_for_migration() {
  have jq && return 0
  case "$os:$family" in
    linux:debian) install_jq_debian ;;
    linux:arch)   install_jq_arch ;;
    *) die "the migration needs jq; install it (brew install jq) and re-run" ;;
  esac
}

take_over_stow() {
  mode=$1
  log "this home links into the Stow dir $stow_dir; taking it over (ADR 0001 D-42)"
  log "packages the removal allowlist removes on this machine, if installed:"
  "$MISE" run remove-packages --dry-run || die "could not list the packages the removal allowlist removes"
  ensure_jq_for_migration
  [ "$os" != macos ] || log "if macOS asks to let this terminal read the Desktop folder, allow it: the migration waits for that answer"
  if ! "$checkout/tasks/migrate" --checkout "$checkout" --stow-dir "$stow_dir" --yes --dry-run; then
    die "the migration's dry run found a conflict (above); nothing was changed. Resolve it, or let the migration save the files and replace them: $checkout/tasks/migrate --checkout $checkout --stow-dir $stow_dir --force, then re-run"
  fi
  [ "$mode" = real ] || return 0
  if [ "$interactive" = 1 ]; then
    ask "Migrate from $stow_dir and converge now? [y/N]"
    case "$reply" in y|Y|yes) ;; *) die "stopped before migrating; nothing was changed" ;; esac
  fi
  "$checkout/tasks/migrate" --checkout "$checkout" --stow-dir "$stow_dir" --yes || die "the migration failed and was rolled back; see its output above"
  mkdir -p "$(dirname "$MIGRATED_MARK")" && printf '%s\n' "$stow_dir" > "$MIGRATED_MARK"
  log "migrated from $stow_dir; it was not touched, so remove it once you are happy"
  migrated=1
}

prepare_omarchy() {
  [ "$distro" = omarchy ] || return 0
  if [ "$1" = dry ]; then
    bash "$checkout/tasks/prepare-omarchy" --checkout "$checkout" --envs "$envs" --dry-run
  else
    bash "$checkout/tasks/prepare-omarchy" --checkout "$checkout" --envs "$envs"
  fi
}

trust_checkout_durably() {
  if ! "$MISE" settings get trusted_config_paths 2>/dev/null | grep -qF "\"$checkout\""; then
    "$MISE" settings add trusted_config_paths "$checkout" >/dev/null
  fi
  "$MISE" trust --quiet >/dev/null 2>&1 || true
}

run_dry_bootstrap() {
  if stow_managed; then
    take_over_stow dry
    "$MISE" bootstrap --dry-run
  else
    prepare_omarchy dry
    if [ "$distro" = omarchy ]; then
      "$MISE" bootstrap --dry-run --force-dotfiles
    else
      "$MISE" bootstrap --dry-run
    fi
  fi
}

converge_with_mise() {
  log "converging with mise bootstrap"
  set --
  if [ "$os" = linux ] && [ ! -d /run/systemd/system ]; then
    log "no systemd on this machine: declared services are installed but not enabled or started"
    set -- "$@" --skip services
  fi
  if [ "$distro" = omarchy ] && [ "$migrated" = 0 ]; then
    set -- "$@" --force-dotfiles
  fi
  stdio_only "$MISE" bootstrap --update --yes "$@"
}

parse_arguments "$@"
detect_host_platform
validate_inputs

interactive=0
if [ -t 0 ] && [ "$yes" = 0 ]; then interactive=1; fi

migrated=0
if [ "$select_only" = 0 ]; then
  unlock_sudo
  install_prerequisites
  install_pinned_mise
fi
resolve_checkout
SECRET_ENVS=$(sed -n 's/^secret_envs = "\(.*\)"$/\1/p' "$checkout/mise.toml" 2>/dev/null | head -1)
load_saved_selection
complete_selection
compute_envs
write_selection
[ "$select_only" = 0 ] || exit 0

cd "$checkout"
raise_open_files_limit
PATH="$HOME/.local/bin:$PATH"; export PATH
export MISE_YES=1
trust_checkout_durably

if [ "$dry_run" = 1 ]; then
  run_dry_bootstrap
  exit 0
fi

if stow_managed; then take_over_stow real; fi
system_update_once
[ "$migrated" = 1 ] || prepare_omarchy real
converge_with_mise
[ "$migrated" = 0 ] || stdio_only "$MISE" run check-machine || log "check-machine reports something to fix (above)"
log "done. Log out and back in (or reboot) so every terminal and app starts with zsh, the new PATH and"
log "the new launchers; until then, run exec zsh in a terminal that is already open."
log "From any directory: machine-setup update (upgrade this computer), machine-setup self-update"
log "(update machine-setup itself), machine-setup check, machine-setup converge."
