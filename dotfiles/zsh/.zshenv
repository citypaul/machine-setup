typeset -U path

source_omarchy_env_bootstrap() {
  if [[ -r /usr/share/omarchy/default/bash/env-bootstrap ]]; then
    () { emulate -L sh; source /usr/share/omarchy/default/bash/env-bootstrap; }
  fi
}

detect_homebrew_prefix() {
  [[ -n "${HOMEBREW_PREFIX:-}" ]] && return
  local prefix
  for prefix in /opt/homebrew /home/linuxbrew/.linuxbrew /usr/local; do
    if [[ -d "$prefix/Cellar" ]]; then
      export HOMEBREW_PREFIX="$prefix"
      return
    fi
  done
}

prepend_brew_and_mise_paths() {
  local dir
  for dir in /home/linuxbrew/.linuxbrew/sbin /home/linuxbrew/.linuxbrew/bin /opt/homebrew/sbin /opt/homebrew/bin; do
    [[ -d "$dir" ]] && path=("$dir" $path)
  done
  path=("$HOME/.local/share/mise/shims" "$HOME/.local/bin" $path)
  export PATH
}

source_omarchy_env_bootstrap
detect_homebrew_prefix
prepend_brew_and_mise_paths
unfunction source_omarchy_env_bootstrap detect_homebrew_prefix prepend_brew_and_mise_paths
