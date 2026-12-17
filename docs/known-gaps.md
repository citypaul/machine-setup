# Known gaps

[Back to the README](../README.md)

What this setup does not do, with the reason for each. Identifiers such as
D-38 or F-68 are entries in [ADR 0001](adr/0001-orchestrator.md), where the
finding or decision is written up.

- the Conquer join against the real network: the role installs Tailscale and
  runs the OIDC login, but the Headscale URL is a placeholder until the
  details are settled (ADR 0001 D-23);
- Linux services without systemd: bootstrap skips the services phase when
  `/run/systemd/system` is absent, so installed packages need not have running
  services. Rex also needs a systemd user session; run `rex server install`
  after logging in if its task skipped;
- a Mac that already has Slack from the App Store: the desktop role now
  installs Slack as a Homebrew cask (ADR 0001 D-38), so delete the App Store
  copy before the first converge there;
- Intel Macs are untested: prerequisite detection, package removal,
  certificate repair and GPG pinentry assume `/opt/homebrew`, not Intel's
  `/usr/local`. Talat is Apple Silicon only and blocks the desktop Dock until
  its entry is removed; Herdr's installer skips Intel (D-38);
- switching personal to work leaves `epubcheck` installed: work has no removal
  declaration for that formula. The `personal-macbook` Dock also pins Spotify
  and Brave after work removes them; use a work-compatible Dock before switching;
- some macOS settings and permissions remain manual: the automatic
  software-update check, the terminal's App Management
  permission and the Notification Center banner time (Full Disk Access)
  are not managed;
- Ghostty needs OpenGL 4.3; a VM whose virtual GPU offers less (the VMPal
  test VMs offer 4.1) closes it at once. The `vm` machine starts it with Mesa's
  software renderer instead (`LIBGL_ALWAYS_SOFTWARE=1`); real hardware keeps
  the GPU;
- the Debian-family desktop layer assumes Ubuntu: Docker's apt source uses
  `/linux/ubuntu` and the detected codename, while `ghostty-linux` skips
  non-Ubuntu distributions. Family detection/base support is not a promise
  that this desktop layer works unchanged on Debian or derivatives;
- Ubuntu Ghostty upgrades: its task installs a downloaded `.deb` once and
  stops when `dpkg` reports it installed. Neither the task nor `update`
  discovers newer `.deb` releases; install a newer compatible build manually.
  Arch's Ghostty is a declared pacman package;
- agent-browser on Linux arm64: browser provisioning skips because its Chrome
  for Testing download is unsupported there. Install a system Chromium and
  pass its executable path with `agent-browser --executable-path`;
- on a Linux desktop: on Debian/Ubuntu 1Password's desktop app exists for
  x86_64 only (arm64 gets the CLI; Omarchy ships the desktop app for both
  x86_64 and arm64 in `[omarchy]`), and its SSH agent is switched on in the
  app's settings by hand; on stock Arch without `[omarchy]`, AUR-only apps
  (1Password, VS Code, Cursor, Brave) are not installed automatically; Google
  Chrome is not declared (Google publishes no Linux arm64 build); Todoist's
  desktop app is installed on x86_64 only (Doist publishes no Linux arm64
  build; the `td` CLI is on every machine);
- moving an existing `~/.ssh/config` into `~/.ssh/config.d/` for you, and
  carrying over a machine's own git settings: both are done by hand before a
  takeover (see [Taking over a machine that Stow manages](taking-over-a-machine.md));
- complete rollback of a takeover: only recorded migration operations are
  replayed. Prerequisite installs and hooks are outside that guarantee, and
  outputs of a partially failed `mise dot apply` can escape journaling.
  Bootstrap's preliminary setup and later convergence are not rolled back;
- `--skip-system-update` leaves no marker, so the next converge without it
  runs the first-install update (ADR 0001 D-40); write the marker by hand on
  a machine you adopt if that is intentional. Create
  `${XDG_STATE_HOME:-$HOME/.local/state}/machine-setup` first, then write its
  `system-updated` file as shown in the [takeover guide](taking-over-a-machine.md);
- accepted unmanaged inventory in `mise.toml` is not installed on rebuild:
  formulae `python@3.12` (hand-made pipx environments depend on it) and
  `spotify-tui` (no longer published by Homebrew), plus casks
  `font-pt-mono` (its download answers 401), `battle-net` and `steam`
  (mise cannot install them), `lazyworktree`
  (mise cannot read its tap) (F-68, D-43);
- convergence does not verify every installed artifact: skills trust
  `~/.claude/.machine-setup-skills-version`, and Herdr's installer trusts the
  app path. Repairing their contents can require reinstalling, not just
  converging. Browser downloads, Herdr integrations, gh extensions and some
  app downloads can warn or skip successfully. Retry `mise run install-browsers`,
  `mise run herdr-integrations` after starting the agents, or
  `mise run gh-extensions` after `gh auth login`; app tasks print their rerun
  command. A missing Talat still blocks the macOS Dock;
- Antigravity CLI checksum coverage: the declaration supplies a SHA-512 digest
  only while the manifest URL matches the requested archive; otherwise it
  returns no checksum. See [Antigravity](antigravity.md);
- `check-machine` cannot see that a cask needs a formula, so such a formula
  must be declared beside the cask, as `ghostscript` is for `mactex` (F-69);
- `mise run update` runs its own `apt-get update` without the retry
  bootstrap has for a lock held just after boot (F-66);
- the documented clean-VM result (ADR 0001 E-29) covers Ubuntu and macOS,
  not Omarchy. Use the [VM workflow](testing.md#trying-it-on-a-vm) to rehearse
  Omarchy and record dated evidence before relying on it.
