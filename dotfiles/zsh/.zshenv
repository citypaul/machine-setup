# Read by every zsh, including non-interactive `ssh host cmd` and cron jobs. Exposes mise shims,
# ~/.local/bin and the Homebrew prefix so mise-managed runtimes and brewed CLI tools resolve without
# an interactive shell (plan.md §4.5). The prefix is added by existence, not by a `brew` binary:
# on Linux mise pours bottles without Homebrew itself.
# On Omarchy, preserve OMARCHY_PATH and its agent-accounts bin when switching the login shell to zsh;
# sourced before mise shims are prepended so mise-managed runtimes and CLIs stay first on PATH.
if [[ -r /usr/share/omarchy/default/bash/env-bootstrap ]]; then
  () { emulate -L sh; source /usr/share/omarchy/default/bash/env-bootstrap; }
fi
typeset -U path
for _machine_setup_dir in /home/linuxbrew/.linuxbrew/sbin /home/linuxbrew/.linuxbrew/bin /opt/homebrew/sbin /opt/homebrew/bin; do
  [[ -d "$_machine_setup_dir" ]] && path=("$_machine_setup_dir" $path)
done
unset _machine_setup_dir
# .zshrc finds brewed zsh plugins and completions under $HOMEBREW_PREFIX, which only `brew shellenv`
# sets; without a brew binary (Linux, mise-poured) take the first prefix that exists.
if [[ -z "${HOMEBREW_PREFIX:-}" ]]; then
  for _machine_setup_dir in /opt/homebrew /home/linuxbrew/.linuxbrew /usr/local; do
    [[ -d "$_machine_setup_dir/Cellar" ]] && { export HOMEBREW_PREFIX="$_machine_setup_dir"; break; }
  done
  unset _machine_setup_dir
fi
path=("$HOME/.local/share/mise/shims" "$HOME/.local/bin" $path)
export PATH
