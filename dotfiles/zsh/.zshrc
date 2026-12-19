for brew_command in brew "${HOMEBREW_PREFIX:-}/bin/brew" /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
  if command -v "$brew_command" >/dev/null 2>&1; then
    eval "$("$brew_command" shellenv)"
    break
  fi
done
unset brew_command

typeset -U path fpath
path=("$HOME/.local/bin" $path)

if [[ -x "$HOME/.local/bin/mise" ]]; then
  eval "$("$HOME/.local/bin/mise" activate zsh)"
elif command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi

fpath=("$HOME/.zsh_autocomplete" $fpath)
if [[ -n "${HOMEBREW_PREFIX:-}" ]]; then
  fpath=("$HOMEBREW_PREFIX/share/zsh/site-functions" $fpath)
fi

export ZSH="${ZSH:-$HOME/.oh-my-zsh}"
DISABLE_AUTO_UPDATE=true
DISABLE_MAGIC_FUNCTIONS=true
plugins=(git)
for omz_plugin in zsh-you-should-use zsh-autosuggestions; do
  if [[ -f "${ZSH_CUSTOM:-$ZSH/custom}/plugins/$omz_plugin/$omz_plugin.plugin.zsh" ]]; then
    plugins+=("$omz_plugin")
  fi
done
unset omz_plugin

if [[ -f "$ZSH/oh-my-zsh.sh" ]]; then
  source "$ZSH/oh-my-zsh.sh"
else
  autoload -Uz compinit
  compinit -i
  HISTFILE="$HOME/.zsh_history"
  HISTSIZE=10000
  SAVEHIST=10000
  setopt appendhistory
fi

if [[ -t 0 ]]; then
  export GPG_TTY="$(tty)"
fi

if [[ -f "$HOME/.fzf.zsh" ]]; then
  source "$HOME/.fzf.zsh"
elif (( $+commands[fzf] )); then
  source <(fzf --zsh)
fi

source "$HOME/.zsh_profile"
[[ -f "$HOME/.zshrc.local" ]] && source "$HOME/.zshrc.local"

for packaged_plugin in zsh-autosuggestions zsh-syntax-highlighting; do
  [[ "$packaged_plugin" == zsh-autosuggestions ]] && (( $+functions[_zsh_autosuggest_start] )) && continue
  for plugin_root in "${HOMEBREW_PREFIX:-}/share" /usr/share; do
    if [[ -f "$plugin_root/$packaged_plugin/$packaged_plugin.zsh" ]]; then
      source "$plugin_root/$packaged_plugin/$packaged_plugin.zsh"
      break
    fi
  done
done
unset packaged_plugin plugin_root
