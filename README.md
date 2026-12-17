# machine-setup

[![ci](https://github.com/citypaul/machine-setup/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/citypaul/machine-setup/actions/workflows/ci.yml)
[![licence: MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)

**One command sets up a Mac or Linux machine from the declarations in this
repository. Run it again to reapply managed state.**

![machine-setup and mise converge macOS, Ubuntu, and Omarchy from one shared machine declaration](docs/images/hero-architecture.jpg)

Packages, apps, dotfiles, language runtimes, git and SSH identity, macOS
preferences and AI coding tools are all declared in this repository. The
declaration is layered, so a personal laptop, a work laptop and a headless
server share one base and differ only where they must.

```sh
machine-setup check               # is this machine what the repo declares?
machine-setup update --dry-run    # what would an upgrade of this computer change?
machine-setup update --yes        # upgrade it
machine-setup self-update         # get the newest machine-setup ...
machine-setup converge            # ... and apply it to this machine
```

This is [Paul Hammond](https://github.com/citypaul)'s own setup, published
whole. Read it for ideas, or fork it and
[make it your own](#make-it-your-own).

## Contents

- [What it manages](#what-it-manages)
- [Why it is built this way](#why-it-is-built-this-way)
- [Set up a machine](#set-up-a-machine)
- [Day to day](#day-to-day)
- [How a machine is described](#how-a-machine-is-described)
- [Make it your own](#make-it-your-own)
- [How it is tested](#how-it-is-tested)
- [Supported platforms and known gaps](#supported-platforms-and-known-gaps)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Licence](#licence)

## What it manages

| What | How | Declared in |
|------|-----|-------------|
| Command-line tools | Homebrew bottles, on macOS and on Linux | `mise.toml` |
| Apps | Homebrew casks and the Mac App Store on macOS; vendor apt repositories and Flatpak on Ubuntu; native pacman packages (plus Omarchy's repository) and x86_64 Flatpak on Arch-family Linux; direct release feeds for Talat and Herdr, and a downloaded Ghostty `.deb` on Ubuntu | `mise/config.macos.toml`, `mise/config.desktop*.toml`, `mise/config.appstore.toml`, `tasks/talat`, `tasks/herdr-app`, `tasks/ghostty-linux` |
| Runtimes and developer CLIs | mise tools: Node, Rust, Terraform, and CLIs from npm, GitHub releases and HTTP downloads | `dotfiles/mise/.config/mise/conf.d/machine-setup.toml` |
| Dotfiles | groups linked file by file into `$HOME`, with explicit rendered or copied entries for Git, SSH and GnuPG | `mise.toml`, `dotfiles/<group>/` |
| Identity | git config rendered per machine, GPG public keys, YubiKey commit signing, SSH config that uses the 1Password agent | `dotfiles/git/`, `dotfiles/gnupg/`, `dotfiles/ssh/`, `tasks/gpg-setup` |
| macOS preferences | Finder, keyboard, the Dock, a LaunchAgent that gives GUI apps the shell's `PATH` | `mise/config.macos.toml`, `mise/config.desktop-macos.toml` |
| AI coding tools | Claude Code, Codex, Gemini CLI, OpenCode, Antigravity, Oh My Pi, Pi, Task Master and agent-browser; pinned skills and a settings merge that keeps other tools' hooks | `mise.toml`, `mise/config.desktop.toml`, `dotfiles/mise/.config/mise/conf.d/machine-setup.toml`, `tasks/claude-skills`, `tasks/merge-claude-settings` |
| Software you no longer want | explicit removals; Homebrew-owned casks on the zap list also lose their data | `remove_*` variables in `mise.toml` and layers; native pacman `state = "absent"` in `mise/config.work-linux-arch.toml` |

## Why it is built this way

- **One tool, not a stack.** The engine is [mise](https://mise.jdx.dev) and
  its `bootstrap` command, plus small shell tasks for what mise does not do.
  No Ansible, no GNU Stow, no Nix. The choice was tested before it was made:
  [ADR 0001](docs/adr/0001-orchestrator.md) records every finding.
- **It starts from nothing.** The first run needs no git, no Homebrew and no
  Xcode Command Line Tools. It installs its own prerequisites, then a pinned
  version of mise, so every machine runs the same engine.
- **Converge and upgrade are separate jobs.** Normal package convergence
  installs missing declarations; `machine-setup update` plans upgrades.
  Bootstrap also runs a system update until its success marker exists and
  applies changed mise and skills pins. Talat, Herdr and some other apps
  update themselves. Advisory tasks and marker-based installs have
  [limits](docs/known-gaps.md).
- **Removal is a list, never a prune.** A package is removed only when a layer
  names it, including hand-installed software on those lists. Other undeclared
  software stays. `machine-setup check` warns about undeclared Homebrew formula
  leaves and casks, except accepted `unmanaged_*` entries and renamed-cask links.
- **Conquer uses browser login.** It joins through OIDC, without reading a
  secret from 1Password. Bootstrap can gate secret-bearing roles on `op whoami`,
  but `secret_envs` is empty and no current role uses that gate.
- **It can take over a machine you already use.** Dotfiles that GNU Stow
  manages are migrated with rollback for recorded operations. Prerequisites,
  hooks and partially failed applies can leave changes; back up first. See
  [Taking over a machine](docs/taking-over-a-machine.md).
- **It is tested on clean machines.** Pull requests run real installs on
  Ubuntu and Arch Linux containers and a macOS runner. Desktop and user-session
  coverage needs VMs; see [How it is tested](#how-it-is-tested).

## Set up a machine

> [!IMPORTANT]
> Run as it stands, this installs Paul's packages, his dotfiles and his git
> identity. That is what you want in a throwaway VM, to watch it work. For a
> machine you keep, [make it your own](#make-it-your-own) first.

On a machine with nothing installed, not even git:

```bash
u=https://raw.githubusercontent.com/citypaul/machine-setup/main/bootstrap.sh; sh -c "$(curl -fsSL $u 2>/dev/null || wget -qO- $u 2>/dev/null || echo 'echo could not download bootstrap.sh >&2; exit 1')" -- --profile personal --role desktop --machine personal-macbook --yes
```

Three flags describe the machine:

| Flag | Chooses | Values in this repository |
|------|---------|---------------------------|
| `--profile` | personal or work. Work omits personal declarations and removes its explicitly listed apps; `epubcheck` is not removed. | `personal`, `work` |
| `--role` | complete desired role list; repeat the flag or separate names with commas. A supplied list replaces saved roles; omission keeps them. | `desktop` (a machine with a screen), `appstore` (Mac App Store apps), `conquer` (Paul's private network) |
| `--machine` | a name for this machine, so it can carry its own exceptions. | `personal-macbook` (Paul's MacBook Pro), `vm` (a test VM), `ci` (the CI runners) |

In a VM, use `--machine vm`. Bootstrap asks for sudo authentication when needed
and refreshes it if it prompted; an existing sudo timestamp is reused without
a refresher. It applies the selection, then asks you to log out and back in.
Choices are saved, so later runs need no flags.

`--dry-run` previews convergence, but can first install prerequisites and mise,
clone the checkout, save selection and trust, and create a migration journal
(or install `jq` for that preview). It is not a no-write mode.

For a headless Linux setup, use a selection without desktop roles and a machine
layer without desktop overrides. `vm` and `personal-macbook` select desktop
dotfiles; macOS installs some GUI apps even without `desktop`. There is no flag
to clear all saved roles. Before switching `personal-macbook` to work, provide
a [work-compatible Dock](docs/bootstrap.md#less-common-commands).

[The first install and `bootstrap.sh`](docs/bootstrap.md) lists what a run
does in order, every flag and the exit codes. If the machine already has
dotfiles and packages of its own, read
[Taking over a machine](docs/taking-over-a-machine.md) before you run
anything.

## Day to day

The first install puts the `machine-setup` command on your `PATH`. It works
from any directory.

| Command | What it does | Flags |
|---------|--------------|-------|
| `machine-setup update` | Upgrades the system's own packages (apt and snaps on Debian/Ubuntu, pacman on Arch/Omarchy; Homebrew and Apple's updates on macOS, never a restart), then declared packages and tools. | `-n`/`--dry-run` previews without applying upgrades. `-y`/`--yes` applies without asking. Otherwise asks at a terminal; without one, prints the plan and exits. |
| `machine-setup self-update` | Fetches and fast-forwards the checkout to its branch's upstream, listing incoming commits. | `-n`/`--dry-run` still fetches Git metadata, but leaves working files and branch position unchanged. |
| `machine-setup converge` | Applies managed state and explicit removals, with the first-update and pin exceptions above. Runs bootstrap with `--yes`. | `--dry-run` previews convergence with the preliminary writes described above. Other flags go to `bootstrap.sh`. |
| `machine-setup check` | Reports `OK`, `WARN`, `FAIL` and `info` against the repository. | `--checkout <dir>` checks another checkout. |
| `machine-setup help`, `--version` | The commands and exit codes; the commit and the checkout the command runs from. | |

Exit codes: `0` done (`check` may still have warnings). `1` a command failed,
or `check` reported a `FAIL`. `2` invalid command, arguments or selection;
see [bootstrap's exit codes](docs/bootstrap.md#exit-codes).

`MACHINE_SETUP_SKIP_SYSTEM_UPDATE=1 machine-setup update --yes` skips only the
system-update step; declared packages and tools still upgrade. Update uses
noninteractive sudo: `--yes` does not authenticate it. Non-root callers need
usable sudo credentials, for example from `sudo -v`, or passwordless sudo.

`machine-setup check` on a converged MacBook (some lines left out):

```text
check-machine: OK    selection: profile=personal roles='desktop' machine=personal-macbook
check-machine: OK    drift: none (mise bootstrap status --missing)
check-machine: OK    login shell: /opt/homebrew/bin/zsh
check-machine: WARN  1Password: CLI present but not signed in; roles that need a secret are skipped until 'op signin'
check-machine: OK    inventory: every installed Homebrew formula and cask is declared or listed as unmanaged
check-machine: 9 checks, 0 failed, 1 warnings
```

Two things to know:

- **`update` and `self-update` are different.** `update` changes the
  computer's packages and leaves the repository alone. `self-update` changes
  the repository checkout and leaves the computer alone; run
  `machine-setup converge` afterwards to apply what arrived.
- **`self-update` only fast-forwards.** Git rejects an update it cannot
  fast-forward or apply. Nonconflicting local edits may survive; a locally
  ahead branch with no incoming commits can report “already up to date”.

## How a machine is described

![Five configuration layers: Base -> OS & Family -> Profile -> Roles -> Machine; later layers override earlier ones](docs/images/layered-config.jpg)

A machine is the sum of its layers. Each layer is one mise config file, and
for the same key the later file wins:

```text
mise.toml                              every machine
└─ mise/config.<os>.toml               macOS or Linux, chosen automatically
   └─ mise/config.<os>-<family>.toml   Linux family, then a distro overlay if present
      └─ mise/config.<profile>.toml    profile + OS/family/distro overlays
         └─ mise/config.<role>.toml    each role + OS/family/distro overlays
            └─ mise/config.machine-<id>.toml   machine + OS/family/distro overlays
```

Adding a tool to every machine is one line in `mise.toml`:

```toml
[bootstrap.packages]
"brew:ripgrep" = "latest"
```

An app that only a personal desktop Mac gets is one line in
`mise/config.personal.toml`:

```toml
"brew-cask:discord" = { os = "macos", env = ["desktop"] }
```

Add its name to `remove_cask_profile` in `mise/config.work.toml` as well, so
that switching the machine to the work profile removes it.

Three rules are not obvious:

- **Dotfile-group lists replace, they do not merge.** A role or machine file
  states its complete list of groups.
- **Removal declarations are explicit.** `remove-packages` concatenates only
  the base, profile and machine `remove_*` variables. Arch also uses native
  pacman `state = "absent"`. Homebrew-owned zap casks lose their data; mise-owned
  casks instead have their recorded app bundles and Caskroom entries removed.
- **Hooks replace per key.** An overlay setting `post-packages`, for example,
  must restate earlier commands it still needs.

[How a machine is described](docs/configuration.md) has the full table of
layers, the dotfile groups and where everything lives.

## Make it your own

Fork the repository, then change the parts that are personal to Paul. Each of
them lives in one place:

| Change | Where |
|--------|-------|
| The repository the installer clones | `REPO_URL_DEFAULT` in `bootstrap.sh`, and the URL in the one-line install |
| Your name and email for git | `git_name` and `git_email` under `[vars]` in `mise.toml` |
| Your GPG public keys | `files/gpg-public-keys.asc` |
| Your packages and apps | the `[bootstrap.packages]` tables in `mise.toml` and `mise/config.*.toml` |
| Your dotfiles | the files under `dotfiles/<group>/` |
| Your AI tooling | replace the installer in `tasks/claude-skills` with yours, keeping its task name and dependency ordering; `bootstrap`, `merge-claude-settings` and `herdr-integrations` depend on it |
| A role you do not need | `mise/config.conquer*.toml` joins Paul's private network; delete the files |
| Your machines | add `mise/config.machine-<id>.toml` for any machine that needs its own exceptions |

Then run the tests. Safe tests use temporary homes and checkouts with stubbed
managers; the harness may also cache bats under `.cache/bats-core`:

```bash
test/run.sh
```

With network access, they check unqualified Homebrew formula and cask names
against the Homebrew API; tapped packages and other managers are not queried.
Some tests state Paul's own choices, such as which dotfile groups each machine
gets; change those to state yours. Push to `main` or open a pull request in your
fork to run real installs on Ubuntu/Arch containers and a macOS runner.

## How it is tested

The suite is [bats](https://github.com/bats-core/bats-core) files under
`test/`, in two kinds:

- **Safe tests** run anywhere. They use a fresh `HOME`, a private copy of the
  checkout and stand-ins for `sudo`, `op`, `tailscale` and the package
  managers.
- **Mutating tests** run a real install and then check the machine: packages,
  drift repair, removal on a profile switch, runtimes, identity, macOS
  preferences. They refuse to run unless `MACHINE_SETUP_ALLOW_MUTATION=1` is
  set, and belong on a VM or a CI runner.

GitHub Actions invokes both kinds on pushes to `main` and pull requests: in an
`ubuntu:24.04` container and an `archlinux:base` container, as root with harness
prerequisites preinstalled, and on a `macos-15` runner. CI excludes `desktop`; Linux Conquer
tests and user-session checks skip without systemd. macOS skips the real
system update. Safe tests needing mise can skip before bootstrap installs it.

Beyond CI, the one-line install has been run on machines restored to a clean
snapshot. On 2026-11-22 it passed on Ubuntu 26.04 (arm64) and on macOS 27
(arm64), each in one uninterrupted run, followed by suite runs with no failures
(15 Ubuntu and 14 macOS skips). [ADR 0001](docs/adr/0001-orchestrator.md) records that run as
E-29. Paul's own MacBook Pro has run from `main` since 2026-11-21.

[Tests](docs/testing.md) lists what each test file proves and how to run them.

## Supported platforms and known gaps

| Platform | State |
|----------|-------|
| macOS on Apple Silicon | supported; in daily use |
| Ubuntu, arm64 and x86_64 | supported; tested as described above |
| Omarchy / Arch Linux, arm64 and x86_64 | declared support; `archlinux:base` CI covers the base path. The documented E-29 VM result does not cover Omarchy; see the [rehearsal workflow](docs/testing.md#trying-it-on-a-vm). |
| Other Debian- and Arch-family distributions | family detection and base layers exist; `--os-family debian` or `arch` overrides detection. The Debian-family desktop layer assumes Ubuntu for Docker and Ghostty. |
| macOS on Intel | untested; Homebrew prerequisite detection, removal, certificate repair and GPG pinentry assume `/opt/homebrew`. Talat blocks the desktop Dock; Herdr skips Intel. |
| Other Linux families, Windows | not supported; `bootstrap.sh` exits with code `2` and changes nothing |

The limits that matter most before you rely on it:

- The `desktop` role on Linux covers fewer apps than on macOS; on Ubuntu/Debian
  the 1Password desktop app exists for x86_64 only (Omarchy ships it for both
  x86_64 and arm64 in `[omarchy]`), and Todoist's Linux desktop app is x86_64 only.
- Some macOS settings and permissions remain manual, including automatic
  software-update checks, App Management and Notification Center banner time.
- Migration rollback covers recorded operations, not prerequisite or hook
  effects or every output of a failed apply. Later convergence is not rolled
  back. Back up first.

[Known gaps](docs/known-gaps.md) records these limits and manual follow-ups,
including browser provisioning on Linux arm64 and Ubuntu Ghostty upgrades.

## Documentation

| Page | Read it when you want to |
|------|--------------------------|
| [The first install and `bootstrap.sh`](docs/bootstrap.md) | know what a run does in order, look up a flag or an exit code, or do a less common job such as switching profile or adding a role |
| [How a machine is described](docs/configuration.md) | add a package, a dotfile group, a role or a machine; see how secrets are handled; find a file |
| [Taking over a machine](docs/taking-over-a-machine.md) | move a machine that GNU Stow manages onto this setup, or rehearse that on a VM |
| [Tests](docs/testing.md) | run the suite, see what each file proves, or try the setup on a VM |
| [Known gaps](docs/known-gaps.md) | check what it does not do |
| [Antigravity desktop and CLI](docs/antigravity.md) | see how one app that needed special handling is installed |
| [ADR 0001](docs/adr/0001-orchestrator.md) | understand why mise was chosen, and read every finding and decision since |
| [The plan](docs/planning/plan.md) | read the original proposal and the reviews of it |

## Contributing

Issues and pull requests are welcome. This is one person's setup, so a fix to
the mechanism (`bootstrap.sh`, `tasks/`, `test/`) is the kind of change that
fits here; your own choice of packages and dotfiles belongs in your fork.

A change to behaviour comes with a test. Run `test/run.sh` before you open a
pull request; CI runs the rest.

## Licence

MIT. See [LICENSE](LICENSE).
