# machine-setup

Declarative macOS and Linux (Debian/Ubuntu, Arch/Omarchy) machine setup orchestrated by `mise bootstrap`.

## Architectural Rules

1. **Prefer `mise` native primitives over shell scripts.** Declare packages (`[bootstrap.packages]`, including `state = "absent"` where `mise` supports it), files (`[bootstrap.files]`, `phase = "pre-packages"`), directories, repos, dotfiles, macOS defaults/Dock/LaunchAgents, and systemd units/services in `mise.toml` and `mise/config.*.toml`. Add a shell script under `tasks/` only when `mise` has no built-in primitive for the job, and record why in the task's `description` or `docs/`.
2. **Use explicit per-platform paths over inline OS/distro branching.** When macOS, Debian, Arch, or Omarchy genuinely diverge, isolate the difference in its own layer (`mise/config.<layer>-<os>[-<family>|-<distro>].toml`) or platform script (`tasks/platform/*`, `test/91-linux-desktop-<family>.bats`) and dispatch once at the entry point. Create platform-specific files only when the platforms actually differ.
3. **Keep `bootstrap.sh` minimal and POSIX `sh`.** It runs under `/bin/sh` (dash on Ubuntu) before `mise` or `git` exist; push post-clone logic into `mise` declarations or `tasks/`.
4. **Ship small, focused pull requests, merge often, and rebase onto `main` after each merge.** Keep each PR to one coherent change so CI, review, and rollback stay fast, and rebase subsequent branches onto `main` immediately after each merge.
5. **Comments are banned; the code captures the semantic intent.** Never add explanatory comments in scripts, configs, dotfiles, or tests. Express intent through meaningful function and variable names, named constants (one constant per rule), and clear control flow. Keep only functional tool directives strictly required by interpreters or linters (`#!` shebangs and `# shellcheck ...` with no trailing prose), plus upstream polyglot files whose `#`-prefixed lines are executable (such as `dotfiles/tmux/.tmux.conf`).

## Non-Obvious Invariants

- **`dotfile_groups` and `[bootstrap.hooks]` replace, never merge.** Every role or machine file setting `dotfile_groups` must state the complete list (including `zsh` and `bin`). Any layer setting a hook key (`pre-packages`, `post-packages`, `post-dotfiles`, `post-defaults`, `final`) replaces that key wholesale — restate earlier commands for that key.
- **`MISE_PIN` in `bootstrap.sh` is the single engine version.** Resolve `mise` via `tasks/lib/platform.sh`'s `find_mise` (`$MISE_BIN` -> `~/.local/bin/mise` -> `PATH`) so distro-installed binaries (e.g. Omarchy's `/usr/sbin/mise`) never shadow the pinned binary.
- **Layer `[bootstrap.files]` relative `source` paths resolve from `mise/`.** Use `../files/<name>` (ASCII-armored UTF-8 for vendor keys; `mise` rejects binary `.gpg` files).
- **Tasks must remain compatible with macOS `/bin/bash` 3.2.** The actual interpreter is selected through `PATH` and may be newer. Expand possibly empty arrays as `${arr[@]+"${arr[@]}"}` under `set -u`, and stick to bash 3.2 syntax.
- **Close inherited file descriptors above 2** (via `stdio_only`) before running commands that can spawn daemons (`mise bootstrap`, `op`, `gpg`, `tailscale`) so bats pipes close cleanly.

## Verification

- Safe tests (fresh `HOME`, stubbed managers; safe on any workstation): `test/run.sh`
- Shell lint: `shellcheck -x bootstrap.sh dotfiles/bin/.local/bin/* $(find tasks -type f)`
- Mutating tests (disposable VM or CI only — `ubuntu:24.04`, `archlinux:base`, `macos-15`): `MACHINE_SETUP_ALLOW_MUTATION=1 test/run.sh`

## Reference (read on demand)

- **History, `mise` quirks, and rejected designs** (before adding a workaround or changing an existing one): `docs/adr/0001-orchestrator.md`
- **Layer load order, dotfile groups, and file map** (when adding a package, group, role, or machine): `docs/configuration.md`
- **Bootstrap phases, flags, and exit codes** (when editing `bootstrap.sh`): `docs/bootstrap.md`
- **Test inventory and VM rehearsal workflow** (when adding or debugging bats tests): `docs/testing.md`
