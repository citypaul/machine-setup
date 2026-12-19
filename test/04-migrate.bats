#!/usr/bin/env bats
load helpers

setup() {
  require_jq
  require_mise
  fresh_home
  CO="$BATS_TEST_TMPDIR/checkout"
  copy_checkout "$CO"
  select_envs "$CO" personal desktop personal-macbook >/dev/null
  STOW="$HOME/.dotfiles"
  mkdir -p "$STOW/zsh"
  local f
  for f in .zshrc .zsh_profile .nvm_setup .pyenv_setup.sh; do
    printf '# old %s\n' "$f" > "$STOW/zsh/$f"
    ln -s ".dotfiles/zsh/$f" "$HOME/$f"
  done
  mkdir -p "$HOME/.config" && printf 'keep = me\n' > "$HOME/.config/unrelated.conf"
  MIGRATE=("$REPO_ROOT/tasks/migrate" --checkout "$CO" --stow-dir "$STOW" --skip-prerequisites --yes)
}

latest_journal() { ls -d "$HOME/.local/state/machine-setup/migration/"*/ | tail -1; }

@test "replaces Stow links with links into the new checkout, applies the new groups, and writes a manifest" {
  run "${MIGRATE[@]}"
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.zshrc")" = "$CO/dotfiles/zsh/.zshrc" ]
  [ "$(readlink "$HOME/.zsh_profile")" = "$CO/dotfiles/zsh/.zsh_profile" ]
  [ "$(readlink "$HOME/.config/ghostty/config")" = "$CO/dotfiles/ghostty/.config/ghostty/config" ]
  [ "$(readlink "$HOME/.config/mise/conf.d/machine-setup.toml")" = "$CO/dotfiles/mise/.config/mise/conf.d/machine-setup.toml" ]
  [ ! -e "$HOME/.nvm_setup" ]
  grep -q 'name = Paul Hammond' "$HOME/.gitconfig"
  [ ! -e "$HOME/.local/share/mise/installs" ]
  [ "$(cat "$HOME/.config/unrelated.conf")" = "keep = me" ]
  [ -f "$(latest_journal)/manifest.before" ]
  [ -f "$(latest_journal)/journal.log" ]
  run bash -c "cd '$CO' && '$(mise_bin)' dot status --missing"
  [ "$status" -eq 0 ]
}

@test "failure after three replacement writes restores the pre-migration tree exactly" {
  local before; before=$(snapshot_tree "$HOME")
  MACHINE_SETUP_MIGRATE_FAIL_AFTER_WRITES=3 run "${MIGRATE[@]}"
  [ "$status" -ne 0 ]
  [[ "$output" == *"rolled back"* ]] || false
  [ "$(snapshot_tree "$HOME")" = "$before" ]
}

@test "failure during verification restores the pre-migration tree exactly" {
  local before; before=$(snapshot_tree "$HOME")
  MACHINE_SETUP_MIGRATE_FAIL_AT=verify run "${MIGRATE[@]}"
  [ "$status" -ne 0 ]
  [[ "$output" == *"rolled back"* ]] || false
  [ "$(snapshot_tree "$HOME")" = "$before" ]
}

@test "a real file at a target is reported as a conflict and nothing changes without --force" {
  rm "$HOME/.zsh_profile"; printf 'edited locally\n' > "$HOME/.zsh_profile"
  local before; before=$(snapshot_tree "$HOME")
  run "${MIGRATE[@]}"
  [ "$status" -ne 0 ]
  [[ "$output" == *".zsh_profile"* ]] || false
  [ "$(snapshot_tree "$HOME")" = "$before" ]
}

@test "with --force a conflicting real file is saved in the journal before it is replaced" {
  rm "$HOME/.zsh_profile"; printf 'edited locally\n' > "$HOME/.zsh_profile"
  run "${MIGRATE[@]}" --force
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.zsh_profile")" = "$CO/dotfiles/zsh/.zsh_profile" ]
  grep -rq 'edited locally' "$(latest_journal)/saved"
}

@test "an existing real ~/.gitconfig is a conflict for the rendered template: refused without --force, saved with it" {
  printf '[user]\n\tname = unrelated\n' > "$HOME/.gitconfig"
  local before; before=$(snapshot_tree "$HOME")
  run "${MIGRATE[@]}"
  [ "$status" -ne 0 ]
  [[ "$output" == *".gitconfig"* ]] || false
  [ "$(snapshot_tree "$HOME")" = "$before" ]
  run "${MIGRATE[@]}" --force
  [ "$status" -eq 0 ]
  grep -q 'name = Paul Hammond' "$HOME/.gitconfig"
  grep -rq 'name = unrelated' "$(latest_journal)/saved"
}

@test "a real ~/.gitconfig is still a conflict, and saved by --force, when a link target is a real file too" {
  rm "$HOME/.zsh_profile"; printf 'edited locally\n' > "$HOME/.zsh_profile"
  printf '[user]\n\tname = unrelated\n' > "$HOME/.gitconfig"
  local before; before=$(snapshot_tree "$HOME")
  run "${MIGRATE[@]}"
  [ "$status" -ne 0 ]
  [[ "$output" == *".zsh_profile"* ]] || false
  [[ "$output" == *".gitconfig"* ]] || false
  [ "$(snapshot_tree "$HOME")" = "$before" ]
  run "${MIGRATE[@]}" --force
  [ "$status" -eq 0 ]
  grep -q 'name = Paul Hammond' "$HOME/.gitconfig"
  grep -rq 'name = unrelated' "$(latest_journal)/saved"
}

@test "a finished migration leaves the mark bootstrap reads, so bootstrap does not take the home over again" {
  run "${MIGRATE[@]}"
  [ "$status" -eq 0 ]
  [ "$(cat "$HOME/.local/state/machine-setup/migrated")" = "$STOW" ]
  grep -q 'MIGRATED_MARK="${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup/migrated"' "$REPO_ROOT/bootstrap.sh"
}

@test "files mise rendered itself are not conflicts: a second run after a migration is not refused" {
  run "${MIGRATE[@]}"
  [ "$status" -eq 0 ]
  run "${MIGRATE[@]}" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"real files"* ]] || false
}

@test "a checkout inside the home directory, which mise reports as ~/ paths, is planned and migrated" {
  local co="$HOME/machine-setup"
  copy_checkout "$co"
  select_envs "$co" personal desktop personal-macbook >/dev/null
  run "$REPO_ROOT/tasks/migrate" --checkout "$co" --stow-dir "$STOW" --skip-prerequisites --yes --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"No such file"* ]] || false
  [[ "$output" =~ \ ([1-9][0-9]*)\ targets\ from ]] || false
  run "$REPO_ROOT/tasks/migrate" --checkout "$co" --stow-dir "$STOW" --skip-prerequisites --yes
  [ "$status" -eq 0 ]
  [ "$(readlink "$HOME/.zshrc")" = "$co/dotfiles/zsh/.zshrc" ]
}

fold_ghostty() {
  mkdir -p "$STOW/ghostty/.config/ghostty"
  printf '# old ghostty config\n' > "$STOW/ghostty/.config/ghostty/config"
  printf '# a theme machine-setup does not manage\n' > "$STOW/ghostty/.config/ghostty/extra-theme"
  ln -s "../.dotfiles/ghostty/.config/ghostty" "$HOME/.config/ghostty"
}

@test "a directory Stow folded into one link is unfolded: managed files are replaced, the rest stay reachable" {
  fold_ghostty
  run "${MIGRATE[@]}" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"unfold"*".config/ghostty"* ]] || false
  [ -L "$HOME/.config/ghostty" ]
  run "${MIGRATE[@]}"
  [ "$status" -eq 0 ]
  [ -d "$HOME/.config/ghostty" ] && [ ! -L "$HOME/.config/ghostty" ]
  [ "$(readlink "$HOME/.config/ghostty/config")" = "$CO/dotfiles/ghostty/.config/ghostty/config" ]
  grep -q 'a theme machine-setup does not manage' "$HOME/.config/ghostty/extra-theme"
  [[ "$output" == *"still linked into the old Stow dir"*"extra-theme"* ]] || false
}

@test "a failure after unfolding restores the folded directory link exactly" {
  fold_ghostty
  local before; before=$(snapshot_tree "$HOME")
  MACHINE_SETUP_MIGRATE_FAIL_AT=verify run "${MIGRATE[@]}"
  [ "$status" -ne 0 ]
  [[ "$output" == *"rolled back"* ]] || false
  [ "$(readlink "$HOME/.config/ghostty")" = "../.dotfiles/ghostty/.config/ghostty" ]
  [ "$(snapshot_tree "$HOME")" = "$before" ]
}

@test "prerequisites run after folded directories are unfolded, so mise can manage ~/.gnupg as a directory" {
  mkdir -p "$STOW/gnupg/.gnupg"
  printf 'keyid-format 0xlong\n' > "$STOW/gnupg/.gnupg/gpg.conf"
  ln -s ".dotfiles/gnupg/.gnupg" "$HOME/.gnupg"
  REAL_MISE=$(mise_bin) MISE_BIN="$FIXTURES/bin/mise-prereq-probe/mise" run "$REPO_ROOT/tasks/migrate" --checkout "$CO" --stow-dir "$STOW" --yes
  [ "$status" -eq 0 ]
  [ -d "$HOME/.gnupg" ] && [ ! -L "$HOME/.gnupg" ]
}

@test "a failure while installing prerequisites rolls the unfold back and leaves the old setup exactly as it was" {
  fold_ghostty
  local before; before=$(snapshot_tree "$HOME")
  FAKE_PREREQ_FAIL="cask failed to install" REAL_MISE=$(mise_bin) MISE_BIN="$FIXTURES/bin/mise-prereq-probe/mise" run "$REPO_ROOT/tasks/migrate" --checkout "$CO" --stow-dir "$STOW" --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"rolled back"* ]] || false
  [ "$(readlink "$HOME/.config/ghostty")" = "../.dotfiles/ghostty/.config/ghostty" ]
  [ "$(snapshot_tree "$HOME")" = "$before" ]
}

@test "a failure in mise dot apply rolls back too (a failing subshell must not skip the rollback)" {
  fold_ghostty
  local before; before=$(snapshot_tree "$HOME")
  FAKE_APPLY_FAIL="apply failed" REAL_MISE=$(mise_bin) MISE_BIN="$FIXTURES/bin/mise-prereq-probe/mise" run "$REPO_ROOT/tasks/migrate" --checkout "$CO" --stow-dir "$STOW" --skip-prerequisites --yes
  [ "$status" -ne 0 ]
  [[ "$output" == *"rolled back"* ]] || false
  [ "$(snapshot_tree "$HOME")" = "$before" ]
}
