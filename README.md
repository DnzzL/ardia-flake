# ardia-flake

[![CI](https://github.com/DnzzL/ardia-flake/actions/workflows/ci.yml/badge.svg)](https://github.com/DnzzL/ardia-flake/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Nix flake](https://img.shields.io/badge/nix-flake-5277C3?logo=nixos&logoColor=white)](https://nixos.wiki/wiki/Flakes)
[![Ardia](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2FDnzzL%2Fardia-flake%2Fmain%2Fsources.json&query=%24.version&label=ardia)](https://github.com/ardia-browser/ardia/releases)

Declarative [Ardia](https://ardia.dev) browser for Nix: a Linux package and a
home-manager module for Chromium flags and extensions, Ardia's settings, themes,
hooks and plugins, and **spaces, each with its own extensions**.

> [!NOTE]
> Unofficial. Not affiliated with or endorsed by Ardia. This flake repackages
> Ardia's upstream releases; Ardia itself is GPL-3.0.

## Table of contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Usage](#usage)
- [Configuration](#configuration)
- [How spaces sync](#how-spaces-sync)
- [Migrating from Arc](#migrating-from-arc)
- [Limitations](#limitations)
- [Contributing](#contributing)
- [License](#license)

## Features

- **Linux package** (x86_64) from upstream releases, with nixpkgs' Chromium
  conventions: `commandLineArgs` override, `NIXOS_OZONE_WL`, sandbox through
  user namespaces, self-updater removed.
- **home-manager module** with the same Chromium options as
  `programs.chromium`: flags, extensions, dictionaries, native messaging hosts.
- **Ardia configuration as code**: `config.json`, themes, `hooks.json` and
  plugins, read live by Ardia.
- **Declarative spaces**: name, colour, icon, default, order and per-space
  extensions, applied when Ardia starts and on each activation.
- **Kept up to date**: CI opens a PR when Ardia or the flake inputs change.

| | Linux (x86_64) | macOS |
|---|---|---|
| Package | `packages.x86_64-linux.ardia`, `overlays.default` | Homebrew cask `ardia` |
| home-manager module | ✅ | ✅ |
| Declarative spaces | ✅ | ✅ |

## Requirements

- Nix with flakes enabled.
- [home-manager](https://github.com/nix-community/home-manager) for the module.
- macOS: Ardia installed with the `ardia` Homebrew cask (for example through
  nix-darwin's `homebrew.casks`). Ardia updates itself with Sparkle, which can't
  write to the Nix store, so the module manages configuration only there.
- Declarative spaces: Ardia's command-line control turned on
  (see [How spaces sync](#how-spaces-sync)).

## Installation

Add the flake as an input:

```nix
{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    ardia = {
      url = "github:DnzzL/ardia-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
  };
}
```

Then import the module in your home-manager configuration:

```nix
{ inputs, ... }:
{
  imports = [ inputs.ardia.homeModules.default ];
  programs.ardia.enable = true;
}
```

Package only (Linux, without the module):

```sh
nix run github:DnzzL/ardia-flake
```

## Usage

```nix
programs.ardia = {
  enable = true;

  # Every space.
  extensions = [ "ghmbeldphafepmbegfdlkpapadhbakde" ]; # Proton Pass

  settings = {
    tabLayout = "top";
    shortcuts.newTab = "cmd+t";
  };

  spaces = {
    Personal = { icon = "🪐"; default = true; };
    Work = {
      color = "blue";
      icon = "💼";
      extensions = [ "nhdogjmejiglipccpnnnanhbledajbpd" ]; # Vue.js devtools, Work only
    };
  };
  spaceOrder = [ "Work" "Personal" ];
};
```

## Configuration

All options are under `programs.ardia`.

### Chromium

Same as home-manager's `programs.chromium`.

| Option | Description |
|---|---|
| `package` | Linux: `pkgs.ardia`, else this flake's package built with your `pkgs`. macOS: `null` |
| `finalPackage` | Read-only: `package` with `commandLineArgs` applied |
| `commandLineArgs` | Chromium flags (Linux only: a Finder-launched app ignores flags) |
| `extensions` | Ids or `{ id, updateUrl, crxPath, version }`, installed in every space at next launch |
| `dictionaries` | Spell-check dictionaries, e.g. `pkgs.hunspellDictsChromium.fr_FR` |
| `nativeMessagingHosts` | Packages providing `etc/chromium/native-messaging-hosts/*.json` |

In a Wayland session, `NIXOS_OZONE_WL=1` turns on native Wayland, as for every
Chromium in nixpkgs. The package also takes nixpkgs' override:
`ardia.override { commandLineArgs = "--enable-features=VaapiVideoDecoder"; }`.

### Ardia

Written to Ardia's config folder (`~/.config/ardia/` on macOS,
`~/.config/ardia/config/` on Linux), which Ardia reads and watches live.

| Option | Description |
|---|---|
| `settings` | `config.json` › `settings`, keys from Ardia's [config allowlist](https://github.com/ardia-browser/ardia/blob/main/docs/config.md) |
| `theme` | `config.json` › `theme` |
| `themes.<name>` | `themes/<name>.json` |
| `hooks` | `hooks.json` ([automation](https://github.com/ardia-browser/ardia/blob/main/docs/automation.md)); the sync hook is appended |
| `plugins.<name>` | `plugins/<name>/`, a folder with its `plugin.json` (Ardia loads plugins on macOS only) |

### Spaces

| Option | Description |
|---|---|
| `spaces.<name>.color` | `plum`, `blue`, `purple`, `pink`, `red`, `orange`, `yellow`, `green` or `neutral` |
| `spaces.<name>.icon` | An emoji |
| `spaces.<name>.default` | New windows open in this space (one space at most) |
| `spaces.<name>.extensions` | Chrome Web Store ids this space should have |
| `spaces.<name>.shareDataWith` | Another space whose cookies, history and extensions it shares (applied at creation) |
| `spaces.<name>.shareTopApps`, `.pinnedCollapsed`, `.syncTabs` | Ardia's per-space switches |
| `spaceOrder` | Sidebar order; undeclared spaces follow |
| `sync.enable` | Apply spaces at launch and activation (default: on when `spaces` is set) |
| `sync.cli` | The `ardia` command to use (default: the package's, or `~/.local/bin/ardia` on macOS) |
| `hooksRunner.enable` | Run Ardia's hooks runner as a user service (default: on when a hook runs a program) |

Unset fields are left as they are in Ardia.

### Policies

Ardia on Linux reads Chromium's policy folder, `/etc/chromium/policies`, so
NixOS' `programs.chromium` (`extraOpts`, `extensions`, `homepageLocation`,
`defaultSearchProviderSearchURL`…) already applies to it, and to Chromium if
both are installed.

## How spaces sync

Ardia keeps spaces in its own state and changes them only through its control
socket. `ardia-sync` applies `spaces` at two moments, never on a timer:

- **When Ardia starts**: a `nix-ardia-sync` hook on `app.launched`, added to
  `hooks.json` and run by Ardia's own hooks runner (`ardia hooks run`), which
  the module declares as a launchd agent or systemd user service.
- **At each home-manager activation**, if Ardia is running. Otherwise it says so
  and skips; the next launch catches up.

Each run:

- creates missing spaces, then fixes colour, icon, switches, default and order;
- **never deletes** a space: an undeclared one is logged and left alone;
- opens the Chrome Web Store page of a missing per-space extension **once**, and
  you click *Add*: Ardia doesn't let programs install extensions silently.
  Offers are remembered in `~/.local/state/ardia-nix/prompted`; delete it to be
  asked again. Removing an id from the list doesn't uninstall the extension.

### Command-line control

The sync needs Ardia's command-line control:

- **macOS**: Settings › Plugins › *Command Line* (puts `ardia` in `~/.local/bin`).
- **Linux**: Settings › Advanced › *Command line*.

> [!WARNING]
> While control is on, programs running as you can drive Ardia through its
> socket. On macOS, programs not signed by Ardia must be allowed in a prompt
> first; on Linux every process of your user is admitted. If that's too much,
> leave `spaces` unset: the rest of the module works without it.

### Troubleshooting

- See the hook: `ardia hooks list`.
- Logs: `~/Library/Logs/ardia-hooks.log` (macOS), `journalctl --user -u ardia-hooks` (Linux).
- Run it again: relaunch Ardia, or re-activate home-manager.
- Don't also run `ardia hooks install`: it would start a second runner.

## Migrating from Arc

Ardia imports Arc itself (tabs, pinned tabs, themes) from its import window. To
make Arc's spaces and per-space extensions declarative, read them from Arc's
data and copy them into `spaces`:

```sh
# Spaces: name and emoji
jq -r '.sidebar.containers[].spaces[]? | objects | "\(.title) \(.customInfo.iconType.emoji_v2 // "")"' \
  ~/Library/Application\ Support/Arc/StorableSidebar.json

# Extensions of one space's profile ("Profile 1", "Profile 2"…)
ls ~/Library/Application\ Support/Arc/User\ Data/Profile\ 1/Extensions
```

uBlock Origin is built into Ardia: leave it out.

## Limitations

- The Linux package is built and smoke-tested (`--version`) in CI, but hasn't
  been run in a desktop session yet. Reports welcome.
- macOS policies (managed preferences for `com.ardia.browser`) aren't handled.
- Linux arm64: Ardia publishes no build.

## Contributing

Issues and pull requests are welcome.

```sh
nix flake check     # ardia-sync tests, module evaluation, formatting (+ package build on Linux)
nix fmt <files>     # format Nix files (nixfmt)
nix build .#ardia   # Linux package
scripts/update.sh   # move sources.json to the latest stable Ardia release
```

`ardia-sync` is tested through its interface: a spec file in, the `ardia call`s
it makes out, against a stubbed `ardia` (`tests/`). Add a case there for any
change to the sync.

## License

[MIT](LICENSE) for this flake. Ardia is licensed under GPL-3.0 by its authors.
