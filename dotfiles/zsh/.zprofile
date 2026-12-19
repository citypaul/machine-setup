typeset -U path

restore_brew_and_mise_path_precedence() {
  local dir
  for dir in /home/linuxbrew/.linuxbrew/sbin /home/linuxbrew/.linuxbrew/bin /opt/homebrew/sbin /opt/homebrew/bin; do
    [[ -d "$dir" ]] && path=("$dir" $path)
  done
  path=("$HOME/.local/share/mise/shims" "$HOME/.local/bin" $path)
  export PATH
}

restore_brew_and_mise_path_precedence
unfunction restore_brew_and_mise_path_precedence
