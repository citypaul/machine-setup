# The first install and `bootstrap.sh`

[Back to the README](../README.md)

`bootstrap.sh` does the first install and every later converge. This page is
its reference: what a run does in order, every flag, the exit codes, where the
selection is saved, and the commands for less common jobs. For everyday use,
see `machine-setup` in the [README](../README.md#day-to-day).

## The one-line install

On a machine with nothing installed, not even git or the Xcode Command Line
Tools:

```bash
u=https://raw.githubusercontent.com/citypaul/machine-setup/main/bootstrap.sh; sh -c "$(curl -fsSL $u 2>/dev/null || wget -qO- $u 2>/dev/null || echo 'echo could not download bootstrap.sh >&2; exit 1')" -- --profile personal --role desktop --machine personal-macbook --yes
```

It downloads the script with `curl` (macOS) or `wget` (a fresh Ubuntu desktop
has no curl) and stops with an error if it cannot download either way.

What happens, in order:

1. Detects the OS and, on Linux, the distro family from `/etc/os-release`.
2. Checks sudo access unless root. If authentication is needed, prompts even
   with `--yes` and starts a refresher for the run. If `sudo -n true` already
   succeeds, it starts no refresher; a cached timestamp can expire later.
3. Installs its own prerequisites: `git`, `curl` and CA certificates via `apt`
   (Debian-family Linux) or `pacman` (Arch-family Linux); the Command Line
   Tools (via `softwareupdate`, with a GUI installer fallback) and Homebrew on macOS.
4. Installs a pinned mise to `~/.local/bin/mise` (always preferred over any
   distro-installed `/usr/sbin/mise`).
5. Uses the supplied checkout or clones to
   `${XDG_DATA_HOME:-$HOME/.local/share}/machine-setup`. Loads selection,
   expands layers and writes profile, roles, machine id and any email override.
   Roles in `secret_envs` would be gated on `op whoami`; that list is empty.
   Conquer uses OIDC and needs no 1Password secret.
6. Saves mise trust, then detects and previews a Stow takeover. On a real run,
   confirms at a terminal and migrates before the system update. Migration
   can itself install declared files, packages and tools and run their hooks;
   see [Taking over a machine](taking-over-a-machine.md).
7. Unless skipped or already marked complete, updates system packages:
   `apt-get full-upgrade` and `snap refresh` on Debian/Ubuntu, `pacman -Syu`
   on Arch/Omarchy, Homebrew and Apple's `softwareupdate` on macOS. Apple
   updates needing a restart are announced without installation. Success
   writes `${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup/system-updated`;
   failure or `--skip-system-update` leaves no marker.
8. On Omarchy without a migration in this run, moves colliding pre-seeded non-git
   `[bootstrap.repos]` directories (such as Omarchy's LazyVim `~/.config/nvim`)
   into a timestamped backup under `${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup/omarchy-backup/`
   via `tasks/prepare-omarchy`, and passes `--force-dotfiles` to `mise bootstrap`
   so `mise` natively replaces Omarchy's pre-seeded dotfiles (saving originals
   in `mise`'s dotfile history).
9. Runs `mise bootstrap --update --yes` to refresh package metadata and apply
   the phases below. Normal package convergence installs missing declarations;
   changed mise and skills pins are applied too. Talat and Herdr self-update
   independently; `machine-setup update` explicitly upgrades packages and tools.
10. Asks you to log out and back in: a desktop session keeps the shell and
    PATH it started with, so terminals such as Ghostty and Alacritty, and
    launchers for new per-user apps, only pick up the change at the next login.

From then on the machine has the `machine-setup` command on its PATH; see
[Day to day](../README.md#day-to-day).

For this checkout's declarations, the mise phases are:

| Phase | What runs here |
|-------|----------------|
| Pre-packages files and hooks | vendor keys, repository sources and directories; Rex pacman setup, Flathub and Cursor repository preparation where selected |
| Packages, then `post-packages` | system packages, Homebrew formulae/casks, Flatpaks and App Store apps; certificate repair and explicit removals, plus Ubuntu Ghostty and Linux Docker group setup where selected |
| Remaining files and services | declared files/directories and Linux Docker/Tailscale services |
| Repos, then dotfiles | Oh My Zsh, NvChad and desktop Alacritty themes; links, templates and copies; `post-dotfiles` sets the login shell, imports Linux session PATH and installs macOS Talat before the Dock |
| macOS preferences and session setup | defaults and Dock, then `post-defaults` restarts Finder/Dock and unhides Library; LaunchAgent sets GUI PATH. No systemd user units are declared directly here. |
| Tools | runtimes and CLIs from the deployed global mise fragment |
| `bootstrap` task, then final hook | skills, Claude settings merge, browsers, Herdr app/integrations, GPG, Talat, gh extensions and Rex server; Conquer's final hook requests OIDC login |

The pinned mise runs `post-packages` after built-in packages when no package
plugins are configured, as here. See its
[phase implementation](https://github.com/jdx/mise/blob/v2026.11.12/src/cli/bootstrap.rs).
On Linux without `/run/systemd/system`, bootstrap skips the services phase: packages
can be installed without their services running. Rex separately needs a
systemd user session; run `rex server install` after logging in if it skipped.
Several tasks are advisory; a successful converge can still require the
manual follow-ups in [Known gaps](known-gaps.md).

## Flags

| Flag | Meaning | Default |
|------|---------|---------|
| `--profile personal\|work` | which declarations load; work removes only its explicit removal list | required the first time |
| `--role <name>` | complete desired list; repeat or use commas (`desktop`, `appstore`, `conquer`); replaces saved roles | saved roles, otherwise none |
| `--machine <id>` | explicit machine id; loads `mise/config.machine-<id>.toml` if it exists | required the first time |
| `--os-family <family>` | Linux only: override detection (`debian`, `arch`); not saved, so repeat when needed | detected |
| `--git-email <addr>` | git `user.email` on this machine; saved, so later runs keep it; `--git-email ''` goes back to the default | `git_email` in `mise.toml` |
| `--dir <checkout>` | use an existing checkout instead of cloning | `${XDG_DATA_HOME:-$HOME/.local/share}/machine-setup` |
| `--repo <url>`, `--ref <ref>` | source and optional ref for a new clone only; neither changes an existing checkout | this repo, remote's default branch |
| `--skip-system-update` | on a first install, do not update the system's own packages first (also `MACHINE_SETUP_SKIP_SYSTEM_UPDATE=1`; any value but `0` or `1` is refused) | off |
| `--stow-dir <dir>` | the GNU Stow dir an existing home links into; taken over once (see [Taking over a machine that Stow manages](taking-over-a-machine.md)) | `~/.dotfiles` |
| `--select-only` | skip installations and save selection; may clone unless `--dir` names an existing checkout, so clone tools must already exist | off |
| `--dry-run` | preview convergence after preliminary setup; can install prerequisites/mise, clone, save selection/trust and create migration journals (plus install `jq` for migration preview) | off |
| `-y`, `--yes` | skip selection and migration questions; fail if required selection is missing (sudo may still prompt) | off (prompts only on a terminal) |
| `-h`, `--help` | print usage and exit | |

`--name=value` works for profile, role, machine, os-family, git-email, dir and
stow-dir. `--repo` and `--ref` require a separate value.

## Exit codes

| Code | Meaning |
|------|---------|
| `0` | done |
| `1` | a step failed; earlier steps stay applied, so fix the cause and run it again |
| `2` | invalid arguments, selection or checkout, or an unsupported platform; checkout and missing-selection errors can follow prerequisite installation |

Argument/platform validation performed before installation makes no changes;
exit `2` alone does not guarantee that nothing changed.

## Where the selection is saved

The saved selection lives in two untracked files in the checkout:
`.miserc.local.toml` (the list of config environments) and `mise.local.toml`
(profile, roles, machine, optional `git_email`, and `dotfiles.root`). Changing
the profile keeps saved roles and machine. A nonempty role list replaces the
saved list: `--role desktop,conquer` selects both, while `--role desktop` drops
Conquer. An empty role value reloads saved roles; there is no clear-all flag.
To clear them, set `roles = ""` in `mise.local.toml`, then run bootstrap with
`--select-only --yes` to regenerate the environments before converging.
The family override is not saved; derivatives needing it must supply it again.

## Less common commands

These run from inside the checkout. After the one-liner that is
`${XDG_DATA_HOME:-$HOME/.local/share}/machine-setup`; on the test VMs it is `~/machine-setup`.
`machine-setup --version` prints the path.

```bash
cd "${XDG_DATA_HOME:-$HOME/.local/share}/machine-setup"
```

Before switching to work, ensure the machine's Dock references only apps that
remain installed. `personal-macbook` pins Spotify and Brave, which work removes;
provide a work-compatible machine/Dock configuration first. Work removes its
listed casks and Linux `cmatrix`, but leaves personal's `epubcheck` installed.

| You want to | Run |
|-------------|-----|
| See whether anything drifted (exit `0` means no) | `~/.local/bin/mise bootstrap status --missing` |
| See the whole declared state | `~/.local/bin/mise bootstrap status` |
| Switch to work after checking machine/Dock compatibility | `./bootstrap.sh --profile work --yes` |
| Switch back | `./bootstrap.sh --profile personal --yes` |
| Select desktop and Conquer (include every role you want to keep) | `./bootstrap.sh --role desktop,conquer --yes` |
| See what the removal allowlist would remove, without removing | `~/.local/bin/mise run remove-packages --dry-run` |
| Join the Conquer network by hand | `~/.local/bin/mise run tailscale-join` |
| See the git identity this machine renders | `git config --global user.email` |
| Use a different git email on this machine (later runs keep it; `''` goes back to the default) | `./bootstrap.sh --git-email you@example.com --yes` |
| Configure YubiKey signing (explains and exits 0 when no key is inserted) | `~/.local/bin/mise run gpg-setup` |
| See which macOS preferences differ from the declared ones | `~/.local/bin/mise bootstrap macos defaults status` |
| Install the gh extensions once `gh auth login` has run | `~/.local/bin/mise run gh-extensions` |
| Install Talat by hand (Apple Silicon, desktop role) | `~/.local/bin/mise run talat` |
| Install the Herdr desktop app by hand (desktop role; the `herdr` CLI comes with every profile) | `~/.local/bin/mise run herdr-app` |
| Install Ghostty on Ubuntu by hand (desktop role) | `~/.local/bin/mise run ghostty-linux` |
| Update only the system's own packages (apt and snaps on Debian/Ubuntu, pacman on Arch/Omarchy; Homebrew and Apple's updates on macOS, never a restart) | `~/.local/bin/mise run system-update` |
