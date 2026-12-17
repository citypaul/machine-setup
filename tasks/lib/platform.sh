# shellcheck shell=bash
# Shared platform, privilege and mise-resolution helpers for tasks/.
# Sourced by bash tasks (not executed directly).

as_root() {
  if [ "$(id -u)" = 0 ]; then "$@"; else sudo -n "$@"; fi
}

# Resolve the mise executable: $MISE_BIN, else bootstrap's pinned ~/.local/bin/mise,
# else one on PATH. Preferring ~/.local/bin/mise prevents a distro-installed /usr/sbin/mise
# (such as Omarchy's mise-bin) from shadowing the repo's pinned binary (ADR 0001 D-47).
find_mise() {
  if [ -n "${MISE_BIN:-}" ] && [ -x "$MISE_BIN" ]; then
    printf '%s\n' "$MISE_BIN"
    return 0
  fi
  if [ -x "$HOME/.local/bin/mise" ]; then
    printf '%s\n' "$HOME/.local/bin/mise"
    return 0
  fi
  command -v mise 2>/dev/null || return 1
}

# Detect the platform dispatch key: macos | debian | arch | unknown.
# Honors MACHINE_SETUP_PLATFORM or MACHINE_SETUP_OS_RELEASE when explicitly set (for tests).
detect_platform() {
  if [ -n "${MACHINE_SETUP_PLATFORM:-}" ]; then
    printf '%s\n' "$MACHINE_SETUP_PLATFORM"
    return 0
  fi
  case "$(uname -s)" in
    Darwin) printf '%s\n' macos; return 0 ;;
    Linux) ;;
    *) printf '%s\n' unknown; return 0 ;;
  esac
  local os_release="${MACHINE_SETUP_OS_RELEASE:-}" id='' id_like=''
  if [ -n "$os_release" ] && [ -r "$os_release" ]; then
    id=$(sed -n 's/^ID=//p' "$os_release" | tr -d "\"'")
    id_like=$(sed -n 's/^ID_LIKE=//p' "$os_release" | tr -d "\"'")
    case " $id $id_like " in
      *" debian "*|*" ubuntu "*) printf '%s\n' debian; return 0 ;;
      *" arch "*) printf '%s\n' arch; return 0 ;;
    esac
  fi
  if command -v apt-get >/dev/null 2>&1; then
    printf '%s\n' debian
  elif command -v pacman >/dev/null 2>&1; then
    printf '%s\n' arch
  elif [ -r /etc/os-release ]; then
    id=$(sed -n 's/^ID=//p' /etc/os-release | tr -d "\"'")
    id_like=$(sed -n 's/^ID_LIKE=//p' /etc/os-release | tr -d "\"'")
    case " $id $id_like " in
      *" debian "*|*" ubuntu "*) printf '%s\n' debian ;;
      *" arch "*) printf '%s\n' arch ;;
      *) printf '%s\n' unknown ;;
    esac
  else
    printf '%s\n' unknown
  fi
}
