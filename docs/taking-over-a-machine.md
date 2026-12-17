# Taking over a machine that Stow manages

[Back to the README](../README.md)

The same command takes over a machine whose dotfiles are GNU Stow links into
`~/.dotfiles`, such as Paul's MacBook Pro:

```bash
cd ~/personal/machine-setup && git pull
./bootstrap.sh --dir "$PWD" --profile personal --role desktop --machine personal-macbook --dry-run   # preview convergence; preliminary setup can write
./bootstrap.sh --dir "$PWD" --profile personal --role desktop --machine personal-macbook             # do it; asks once before migrating
```

When a top-level dotfile or an entry in `~/.config` links into the Stow dir,
bootstrap, before it converges:

1. Lists the packages the removal allowlist would remove from this machine.
2. Runs `tasks/migrate --checkout "$PWD" --stow-dir "$HOME/.dotfiles" --dry-run`.
   Conflicting real files stop migration and subsequent convergence. Earlier
   prerequisite installation, checkout, selection and trust changes remain.
3. Asks once at a terminal (`--yes` skips the question), then migrates.
   Recorded operations are journaled under
   `~/.local/state/machine-setup/migration/` and replayed in reverse on failure.
4. Converges as usual, then runs `check-machine`.

Bootstrap's `--dry-run` can install prerequisites, mise and migration's `jq`,
clone the checkout, and save selection/trust. A conflict-free migration dry-run
creates a journal too. Neither is a no-write mode.

Before you start on a Mac you already use (learned taking over the MacBook
Pro, ADR 0001 F-64):

- **Back up.** Rollback covers recorded migration operations, not prerequisite
  installs or hooks. A failed `mise dot apply` can leave new outputs before
  they are journaled. Bootstrap's earlier setup and the converge after migration
  (packages, Dock, Claude settings merge) are not rolled back.
- **Carry over what the repo's files replace.** Move your own hosts from
  `~/.ssh/config` into `~/.ssh/config.d/` (any file name), your machine's git
  settings (signing key, `git-lfs` filters, extra aliases) into
  `~/.gitconfig.local`, and your own shell lines into `~/.zshrc.local`. The
  repo's files include all three. Shell and SSH overrides are left alone;
  with a signing key detected, `gpg-setup` writes or replaces `user.signingkey`,
  `commit.gpgsign` and `gpg.program` in `~/.gitconfig.local`.
- **Delete an App Store copy of Slack**: the desktop role installs the cask.
- **Decide about the system update.** A first install upgrades every Homebrew
  package and runs Apple's updates. To skip that on a Mac that is already in
  use, pass `--skip-system-update`, and afterwards write the marker by hand so
  a later converge does not run it either:

  ```bash
  state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup"
  mkdir -p "$state_dir"
  date -u '+%Y-%m-%dT%H:%M:%SZ' > "$state_dir/system-updated"
  ```

- **Run the `--dry-run` first.** It lists every real file that sits where the
  repo wants a link or a rendered file. To save conflicts in the journal and
  replace them, run this from the selected checkout, then rerun bootstrap:

  ```bash
  tasks/migrate --checkout "$PWD" --stow-dir "$HOME/.dotfiles" --force
  ```

On macOS, allow the terminal to read the Desktop folder if asked: the
migration waits for that answer (ADR 0001 F-47). It runs once; later runs only
converge. Before deleting `~/.dotfiles`, relocate every surviving link into it.
Migration warns about retained links in unfolded directories, but unmanaged
links elsewhere need checking too. The old directory itself is left in place.
`--stow-dir` names a Stow dir kept somewhere else.

## Direct migration flags

Run from a checkout with selection saved and mise and `jq` available. Direct
migration does not prompt; bootstrap owns the confirmation step.

| Flag | Meaning |
|------|---------|
| `--checkout <dir>` | required selected machine-setup checkout |
| `--stow-dir <dir>` | old Stow directory; defaults to `~/.dotfiles` |
| `--dry-run` | inspect conflicts and write a journal without swapping dotfiles |
| `--force` | save conflicting real files in the journal, then replace them |
| `--skip-prerequisites` | skip `mise bootstrap --only files,packages,tools`; use only when those prerequisites are already available |
| `--yes`, `-y` | accepted and discarded; direct migration never asks |

Exit `3` means conflicts need resolving; `2` means invalid arguments/checkout;
`1` means failure; `0` means the preview or migration completed. Journals use
`~/.local/state` even when `XDG_STATE_HOME` is set; the completed-migration
marker uses `${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup/migrated`.

## Rehearsing the migration on a VM

Run this on the macOS VM before touching a real Mac. Snapshot the VM after
step 2 so the rehearsal can be repeated. Steps 1 and 2 recreate the old
setup the way it is on Paul's Mac: Oh My Zsh as a real checkout, and only the
eight Stow packages that are live there, not everything `./install.sh` stows.

1. Install the Command Line Tools (a dialog opens; wait for it to finish),
   then Homebrew, then Stow and Oh My Zsh:

   ```bash
   xcode-select --install
   ```

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" && eval "$(/opt/homebrew/bin/brew shellenv)"
   ```

   ```bash
   brew install stow && git clone https://github.com/ohmyzsh/ohmyzsh.git ~/.oh-my-zsh
   ```

2. Clone the old dotfiles and stow the live packages:

   ```bash
   git clone https://github.com/citypaul/.dotfiles ~/.dotfiles && cd ~/.dotfiles && stow zsh tmux gnupg alacritty zellij .oh-my-zsh ghostty herdr
   ```

3. Clone this repo to `~/machine-setup`, save the selection, and install the
   pinned mise (the selection step installs nothing):

   ```bash
   git clone https://github.com/citypaul/machine-setup ~/machine-setup
   ```

   ```bash
   cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --profile personal --role desktop --machine vm --select-only --yes
   ```

   ```bash
   curl -fsSL https://mise.run | MISE_VERSION=$(sed -n 's/^MISE_PIN="\(.*\)"$/\1/p' ~/machine-setup/bootstrap.sh) MISE_INSTALL_PATH="$HOME/.local/bin/mise" sh
   ```

4. Dry run, then the migration, then a converge and `check-machine`:

   ```bash
   cd ~/machine-setup && tasks/migrate --checkout "$PWD" --stow-dir ~/.dotfiles --dry-run
   ```

   ```bash
   cd ~/machine-setup && tasks/migrate --checkout "$PWD" --stow-dir ~/.dotfiles
   ```

   ```bash
   cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --yes && ~/.local/bin/mise run check-machine
   ```

5. Restore the snapshot, repeat step 3 to restore this checkout and mise,
   then rehearse a failure. Compare the managed files and links before and
   after rollback; prerequisite and hook effects remain outside the journal.

   ```bash
   cd ~/machine-setup && MACHINE_SETUP_MIGRATE_FAIL_AT=verify tasks/migrate --checkout "$PWD" --stow-dir ~/.dotfiles
   ```
