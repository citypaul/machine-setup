# How a machine is described

[Back to the README](../README.md)

Everything is a mise config file: `mise.toml` in the repo root and one file per
layer in `mise/`. Files load in this order,
and for the same key the later file wins:

| File | Loaded when | Holds |
|------|-------------|-------|
| `mise.toml` | always | dotfile groups, base packages, files/directories, repos, tasks and hooks; the `mise` group deploys the global runtime config |
| `mise/config.macos.toml`, `mise/config.linux.toml` | automatically for the OS | casks and formulae on macOS; shared Linux hooks and session-path task |
| `mise/config.linux-debian.toml`, `mise/config.linux-arch.toml` | automatically for the Linux family | base `apt` (Debian/Ubuntu) or `pacman` (Arch/Omarchy) packages |
| `mise/config.personal.toml`, `mise/config.personal-linux-<family>.toml`, `mise/config.work.toml`, `mise/config.work-linux-arch.toml` | `--profile` | personal-only apps (macOS and Linux family); the work removal allowlist (`cask`, `apt`), plus native `state = "absent"` pacman removals on Arch |
| `mise/config.desktop.toml`, `mise/config.conquer.toml`, `mise/config.appstore.toml` | each `--role` | desktop's full dotfile-group list and apps; the Conquer join; App Store apps (opt in once signed in) |
| `mise/config.<role>-<os>[-<family>\|-<distro>].toml` | automatically with the role | `conquer-macos` (app and CLI wrapper), `conquer-linux` (service) + `conquer-linux-debian` / `conquer-linux-arch`; `desktop-macos` (Dock, iTerm2 profile), `desktop-linux` (Docker service, Alacritty font size) + `desktop-linux-debian` (Ubuntu-oriented apt repos, Ghostty, Flatpaks) / `desktop-linux-arch` (Arch `[extra]` packages) / `desktop-linux-omarchy` (Omarchy GUI packages) |
| `mise/config.machine-<id>.toml`, `mise/config.machine-vm-linux.toml` | `--machine <id>`, then matching overlays | full group list and exceptions: `personal-macbook` (Paul's MacBook Pro, its own Dock), `vm` (Ubuntu, Omarchy and macOS test VMs; Linux Ghostty software rendering), `ci` (runners) |

Bootstrap expands each profile, role and machine as `<name>`, `<name>-<os>`,
`<name>-<os>-<family>`, then `<name>-<os>-<distro>`, loading overlays only when
their files exist. Base OS, family and any distro overlay load first; roles
load in the supplied order, then the machine. Only Omarchy gets a distinct
distro overlay today. Linux family detection does not guarantee desktop
compatibility: Docker's Debian-family source uses Ubuntu, and the Ghostty
installer skips other distributions.

Three rules that are not obvious:

- **Dotfile-group lists replace, they do not merge.** A role or machine file
  adding Ghostty to the base says
  `["zsh", "mise", "git", "gnupg", "ssh", "bin", "tmux", "zellij", "herdr", "ghostty"]`.
  Tests check that every machine retains both `zsh` and `bin`.
- **Removal is an explicit allowlist, never a prune.** `remove-packages`
  concatenates only the base, profile and machine variables for each manager
  (`remove_cask_base`, `remove_cask_profile`, `remove_cask_machine`, and so on).
  Arbitrary role-specific variables are not consumed. Arch also declares
  pacman removals with native `state = "absent"`. Undeclared software outside
  these removal declarations stays, even when installed by hand; named
  software can be removed regardless of who installed it.
- **Hooks replace per key, never merge.** An overlay setting `pre-packages`,
  `post-packages`, `post-dotfiles`, `post-defaults` or `final` must restate
  earlier commands for that key that should still run.

`remove_cask_zap_*` is destructive: Homebrew-owned casks use `brew uninstall
--cask --zap`, removing their data too. Karabiner Elements is on the base zap
list. For mise-owned casks, the task instead removes recorded app bundles and
their Caskroom entries; it does not run Homebrew's zap cleanup. Unknown cask
ownership is skipped.

## Mac App Store IDs

Numeric `mas` IDs declared in `mise/config.appstore.toml` (opt-in `appstore` role)
and `remove_mas_base` in `mise.toml`:

| ID | App | Where |
|----|-----|-------|
| `441258766` | Magnet | `mise/config.appstore.toml` |
| `411643860` | DaisyDisk | `mise/config.appstore.toml` |
| `1091189122` | Bear | `mise/config.appstore.toml` |
| `1532419400` | MeetingBar | `mise/config.appstore.toml` |
| `571213070` | DaVinci Resolve | `mise/config.appstore.toml` |
| `1497506650` | Yubico Authenticator | `mise/config.appstore.toml` |
| `457622435` | Yoink | `mise.toml` (`remove_mas_base`) |

## Dotfiles

A dotfile group is a folder laid out like your home directory, the same shape
as a GNU Stow package: `dotfiles/zsh/.zshrc`, `dotfiles/ghostty/.config/ghostty/config`. mise
links ordinary group files into `$HOME` (`symlink-each`), so editing `~/.zshrc`
edits the checkout and repository updates reach linked files immediately.
Explicit entries render Git/SSH/GPG-agent templates or copy `gpg.conf` instead;
source changes to those need another apply. The final machine layer can replace
a role's group list: `ci` retains the base list even with `desktop` selected.

| Group | Deployed when | Notes |
|-------|---------------|-------|
| `zsh` | always | `.zshenv` sources Omarchy's `env-bootstrap` when present and puts mise's shims first for non-interactive shells, `.zprofile` keeps them first after macOS `path_helper`, `.zshrc` activates mise interactively; `claude-profile NAME` and `claude-personal` run Claude Code with a separate config directory per profile (opt-in; the machine default goes in `~/.zshrc.local`) |
| `rex` | `desktop` role, `personal-macbook` and `vm` machines | the primary terminal's `~/.config/rex/init.lua`; it binds nothing, so Rex keeps its default key bindings |
| `bin` | always | commands linked into `~/.local/bin`: `machine-setup` (see [Day to day](../README.md#day-to-day)) and `gpg-auto-sign`, the YubiKey-aware signing wrapper |
| `mise` | always | global `[tools]` and settings in `~/.config/mise/conf.d/machine-setup.toml`, npm defaults and Linux session environment |
| `git` | always | rendered `.gitconfig`, including `.gitconfig.local` |
| `gnupg` | always | private copy of `gpg.conf` and rendered `gpg-agent.conf` |
| `ssh` | always | rendered config, including `~/.ssh/config.d/*` and the OS-specific 1Password agent path |
| `tmux` | always | tmux config |
| `zellij` | always | Zellij config |
| `herdr` | always | workspace-manager config |
| `ghostty` | `desktop` role, `personal-macbook` and `vm` machines | XDG and Library config paths |
| `alacritty` | `desktop` role, `personal-macbook` and `vm` machines | terminal config importing the theme checkout and OS-specific font size |
| `dotfiles/claude/settings.json` | always, but not linked | merged into `~/.claude/settings.json` by `tasks/merge-claude-settings`, keeping hooks you or herdr added |

[Rex](https://www.superlogical.com/rex) is the primary terminal. Its `init.lua`
binds nothing on purpose, so Rex's default key bindings always win; the tmux,
Zellij, Alacritty and Ghostty groups are still deployed but are not carried
into Rex. Rex is installed on every machine: on macOS via `brew-cask:rex-app`
(and pinned in the desktop Dock), and on Linux via Superlogical's native `rex`
package repositories (`apt` on Debian/Ubuntu with an apt pin above Debian's
Perl `rex`, `pacman` `[rex]` on Arch/Omarchy) plus `tasks/rex-server` to enable
the per-user systemd service when a user session is running. Theme and font live
in Rex's Settings window, not in `init.lua`. After editing the file, run
`rex config check`, then `rex config reload`.

## Secrets and 1Password

`secret_envs` in `mise.toml` is empty: no current role reads a 1Password
secret. Conquer uses OIDC browser login, with no shared key stored or read.
The dormant gate checks `op whoami` for any selected role listed in
`secret_envs`, omits that role's environments if locked, and retains the role
in saved selection so a later run can retry after sign-in. The gate checks
sign-in only; a future secret-consuming task must handle secrets safely itself.

## Where things live

| Path | What |
|------|------|
| `bootstrap.sh` | the first install and every converge; POSIX sh |
| `mise.toml`, `mise/config.*.toml`, `.miserc.toml` | the declared state, one file per layer |
| `dotfiles/<group>/` (`zsh`, `rex`, `ghostty`, `git`, `gnupg`, `ssh`, `bin`, `tmux`, `zellij`, `herdr`, `alacritty`, `mise`, `claude`) | dotfile groups and the Claude settings source |
| `dotfiles/bin/.local/bin/machine-setup` | the `machine-setup` command, linked into `~/.local/bin` on every machine |
| `tasks/` | the shell tasks mise runs, among them `remove-packages`, `merge-claude-settings`, `migrate`, `check-machine` and `update` |
| `tasks/lib/platform.sh` | shared platform detection, noninteractive root execution and pinned-mise lookup |
| `tasks/platform/*` | platform-specific system-update implementations and Rex pacman repository setup |
| `files/` | vendor public keys, GPG public keys and the iTerm2 profile; layer-relative sources use `../files/` |
| `test/` | the bats suite and its fixtures |
| `.github/workflows/ci.yml` | Ubuntu/Arch containers and macOS runner jobs, on pushes to `main` and pull requests |
| `docs/adr/0001-orchestrator.md` | the orchestrator decision, every finding, every executed result |
| `docs/planning/plan.md` | proposal v4, open decisions, the review ledger, the slices |

The less obvious entry points:

| Helper or task | Invoked by | Purpose |
|----------------|------------|---------|
| `tasks/prepare-omarchy` | directly by `bootstrap.sh`, before convergence | back up colliding non-git repo directories; mise handles dotfile replacement |
| `tasks/migrate` | directly by bootstrap for Stow takeover, or manually | journal dotfile migration; not a declared mise task |
| `rex-repo-arch` | Arch `pre-packages` hook | trust the vendored key, include the Rex pacman source and refresh metadata |
| `flathub`, `cursor-repo` | Linux desktop `pre-packages` hooks (Cursor on Debian-family only) | install Flatpak/add the user remote; prevent duplicate Cursor apt sources |
| `fix-brew-certs`, `remove-packages`, `ghostty-linux`, `docker-group` | `post-packages`, with platform/role additions | repair TLS certificates, apply removal lists, install Ubuntu Ghostty, add Docker group membership |
| `install-browsers` | `bootstrap` task after tools | install agent-browser's Chromium where supported; advisory |
| `claude-skills`, `merge-claude-settings`, `herdr-integrations` | `bootstrap` task, ordered by dependencies | install the pin, merge settings after it, then attempt agent integrations |
| `system-update` | directly by bootstrap until marked complete; also by `update` | dispatch to `tasks/platform/system-update-*` for system upgrades |

See [bootstrap phases](bootstrap.md) for the remaining hooks and tasks.
