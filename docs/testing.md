# Tests

[Back to the README](../README.md)

The suite is [bats](https://github.com/bats-core/bats-core) files under
`test/`, one per gate or slice, run in name order. Files `00` to `09`, and
`11`, are safe anywhere: they use a fresh `HOME`, a private copy of the
checkout and stand-ins for `op`, `tailscale`, `sudo` and the package managers.
The harness also uses temporary working directories and may cache bats in
the repository's `.cache/bats-core`; writes are not confined to the test HOME.
The other files from `10` to `95` change the machine they run on and refuse to
run unless `MACHINE_SETUP_ALLOW_MUTATION=1` is set.

| File | Proves |
|------|--------|
| `00-bootstrap-cli` | flags, OS/family detection, selection, sudo refresh, pinned mise, first-update controls and Omarchy preparation |
| `00-bootstrap-migration` | Stow preview, migration and convergence run in order, once; conflicts stop migration/convergence after preliminary bootstrap setup; homes without Stow links skip migration |
| `00-suite-hygiene` | `[[ ]]` and `!` assertions use `\|\| false` so bats enforces them |
| `01-layering` | layer expansion, complete group lists retaining `zsh` and `bin`, personal declarations absent from work, removal composition and platform declarations |
| `02-secrets` | a fixture marks Conquer secret-bearing to exercise locked/unlocked `op whoami` gating and saved-role retention; production `secret_envs` is empty, and no secret-key handling is tested |
| `03-merge-claude-settings` | the settings merge keeps foreign hooks, is idempotent and atomic |
| `04-migrate` | recorded dotfile state is restored after injected mid-swap or verification failures in fixtures; not complete prerequisite/hook or failed-apply rollback coverage |
| `05-inventory` | declared manager names, App Store ids confined to the opt-in role and exact skills tag; with network access, unqualified Homebrew formula/cask names exist in the API (tapped names skipped; other managers not queried) |
| `06-check-machine-update` | selection/mise/drift failures, warnings, inventory, Conquer state and updater controls; noninteractive update without `--yes` previews only |
| `07-herdr-app` | desktop-only app installation, checksum/signature rejection, existing-install skips and advisory download failures |
| `08-claude-profiles` | `claude-profile` and `claude-personal` give Claude Code the right config directory for one command, and change nothing otherwise |
| `09-fix-brew-certs` | the CA bundle for brewed TLS clients replaces one the user may not write, and a current one is left alone |
| `09-remove-packages` | `tasks/remove-packages` safely skips `--apt` on Linux hosts without `dpkg` (Arch uses native `state = "absent"`) |
| `09-rex` | `tasks/platform/rex-repo-arch` (key trust, idempotent pacman.conf include, pacman sync) and `tasks/rex-server` (systemd user service) |
| `09-system-update` | the system update: apt and snaps on Debian-family Linux, pacman on Arch-family Linux, Homebrew and Apple's updates on macOS, a restart-needing update only announced, failures and `--dry-run` |
| `10-bootstrap` | a real bootstrap: mise, packages, casks, pre-existing Homebrew apps left alone |
| `11-machine-setup-command` | `machine-setup` from another directory: `update`, `check` and `converge` run in the checkout with their flags and exit status; `self-update` fast-forwards the checkout, lists what arrived, and stops when it cannot; `--version`, help, and exit 2 for an unknown command or flag |
| `20-runtime-env` | runtimes and CLIs resolve in interactive/login/empty-environment shells and over SSH; version switching, TLS, GUI PATH, browser provisioning, repos, terminal configs, gh extensions, Omarchy environment and Rex user service |
| `30-drift` | a deleted dotfile or package is reported and repaired |
| `40-removal` | switching to `work` removes only the allowlisted personal apps |
| `50-ai-tooling` | pinned skills and settings merge, Herdr/OpenCode integration, npm agent CLIs and Oh My Pi; Antigravity and Claude resolve through mise with self-updaters disabled |
| `60-conquer` | Tailscale installation and Linux daemon; stubbed connected/login/unresponsive states test the join behavior, not a real Headscale login |
| `70-identity` | git identity with the configurable email, private GPG files with this OS's pinentry and the public keys imported, the YubiKey-aware signing task, ssh config with the 1Password agent |
| `80-macos-extras` | Finder/keyboard preferences; desktop Dock, iTerm2 profile, Alacritty theme, Rex/Ghostty configs and font sizes; Talat and Herdr app installation/signature checks |
| `90-linux-desktop` | shared Linux desktop invariants: Ghostty config and font sizes, Alacritty font size, Docker with the user in its group, Flathub user remote and (on x86_64) Todoist Flatpak, Herdr app, no drift |
| `91-linux-desktop-debian` | Ubuntu-oriented desktop checks on Debian-family hosts: vendor apt apps, Firefox, Alacritty, Ghostty (`ghostty-linux`) and Flatpak Obsidian; this does not establish support for other derivatives |
| `91-linux-desktop-arch` | Arch-family Linux desktop packages: Firefox, Alacritty, Ghostty and Obsidian from Arch `[extra]`; on Omarchy, 1Password, VS Code, Cursor and Brave from `[omarchy]` |
| `95-check-machine-update` | check-machine has no failures on a converged machine (warnings allowed); update dry-run leaves it converged |

```bash
test/run.sh                                    # safe files run, mutating files skip
test/run.sh test/03-merge-claude-settings.bats # one file
MACHINE_SETUP_ALLOW_MUTATION=1 test/run.sh     # everything; VM or CI runner only
```

`test/run.sh` uses `BATS_BIN`, then `bats` from `PATH`, or downloads bats-core
into `.cache/bats-core`. Tests needing mise, jq, git or zsh skip when those
prerequisites are unavailable; the inventory API test also needs curl and
network access. Set `MISE_BIN` to the repository's pinned mise for local runs.

| Control | Meaning |
|---------|---------|
| `BATS_BIN` | explicit bats executable |
| `MISE_BIN` | mise executable for safe tests; otherwise the helpers prefer `~/.local/bin/mise`, then PATH |
| `MACHINE_SETUP_ALLOW_MUTATION=1` | enable real machine changes; disposable VM/CI only |
| `MACHINE_SETUP_TEST_ROLES` | roles for real bootstrap/Conquer tests; defaults are `desktop` for bootstrap and `desktop,conquer` for Conquer tests |
| `MACHINE_SETUP_TEST_MACHINE` | machine id for real bootstrap; defaults to `vm` |
| `MACHINE_SETUP_TEST_GRACE` | seconds for bats to exit after every test has reported; defaults to `60` |
| `MACHINE_SETUP_SKIP_SYSTEM_UPDATE=1` | skip real system updates while still testing declared package/tool setup |

GitHub Actions invokes the suite on pushes to `main` and pull requests, in
`ubuntu:24.04` and `archlinux:base` containers as root (only harness prerequisites
preinstalled), and on a `macos-15` runner with Homebrew. It selects machine
`ci` and roles `conquer`, excluding desktop. Linux Conquer tests skip without
systemd; user-session checks skip without a user manager. macOS sets the
system-update override. Early safe tests needing mise may skip before
`10-bootstrap` installs it. Invoking the suite does not exercise every test.

## Trying it on a VM

The Ubuntu and macOS VMPal VMs ("Ubuntu VM 1", "macOS VM 2") mount the host's
`~/Downloads`. The working tree is mirrored to `~/Downloads/machine-setup`;
inside a VM, refresh the copy and work from it:

```bash
rsync -a --delete --exclude=.cache --exclude=.miserc.local.toml --exclude=mise.local.toml /media/VMPal/Downloads/machine-setup/ ~/machine-setup/   # Ubuntu
rsync -a --delete --exclude=.cache --exclude=.miserc.local.toml --exclude=mise.local.toml "/Volumes/My Shared Files/Downloads/machine-setup/" ~/machine-setup/   # macOS
```

Then, inside the VM:

```bash
cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --profile personal --role desktop --machine vm --yes       # first time
cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --yes                                                      # converge
cd ~/machine-setup && ~/.local/bin/mise bootstrap status --missing                                           # drift check
rm ~/.zshrc && cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --yes && ls -l ~/.zshrc                     # break, repair
cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --profile work --yes                                       # explicit work removals; epubcheck remains
cd ~/machine-setup && ./bootstrap.sh --dir "$PWD" --profile personal --yes                                   # and back
cd ~/machine-setup && MACHINE_SETUP_ALLOW_MUTATION=1 test/run.sh                                             # suite; inspect skips too
```

The `vm` machine also covers Omarchy. In a disposable Omarchy VM, copy or
clone the checkout into `~/machine-setup`, take a snapshot, and run the same
commands above in a logged-in user session with working sudo. Check that
`/etc/os-release` has `ID=omarchy`, the selection includes
`desktop-linux-arch` and `desktop-linux-omarchy`, pre-seeded non-git NvChad
targets are backed up, a second converge is clean, and Rex's user service and
the `90`/`91` desktop checks run. Use the VM's actual shared-folder mount if
mirroring; its path is not assumed here.

The dated clean-VM evidence is ADR 0001 E-29 (2026-11-22): Ubuntu 26.04.1 arm64
and macOS 27.0.1 arm64, with 15 and 14 suite skips respectively. It is not an
executed Omarchy result. Record the commit, OS/architecture, commands, exit
codes, skips and log path when rehearsing Omarchy.

The harness prints to stdout; it does not retain run logs. Agents can keep
them under `.cache/runs/` by convention. For example, in the VM's Bash shell:

```bash
cd ~/machine-setup
mkdir -p .cache/runs
set -o pipefail
MACHINE_SETUP_ALLOW_MUTATION=1 test/run.sh 2>&1 | tee ".cache/runs/$(date -u +%Y%m%dT%H%M%SZ).log"
```

To rehearse a fresh machine, as ADR 0001 E-29 did: revert the VM to its clean
snapshot ("Clean + passwordless sudo 2026-11-04"), start it, and run the
one-line install from [Set up a machine](bootstrap.md#the-one-line-install) with `--machine
vm`. Then run the suite from `${XDG_DATA_HOME:-$HOME/.local/share}/machine-setup`, where the
one-liner puts the checkout. Two things about the snapshots: on the macOS one
sudo asks for a password, despite its name, and the full suite needs
passwordless sudo, so add it before running the tests; and the macOS VM may
need a second start after a revert, because the snapshot holds a suspended
session that a newer macOS cannot resume.
