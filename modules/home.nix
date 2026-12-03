# programs.ardia: home-manager module.
# Chromium side (package, flags, extensions, dictionaries, native messaging)
# mirrors home-manager's programs.chromium; Ardia side (settings, themes,
# hooks, plugins) writes Ardia's own config folder; spaces go through
# ardia-sync and the control socket.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    mkOption
    mkEnableOption
    mkIf
    types
    literalExpression
    ;
  cfg = config.programs.ardia;
  json = pkgs.formats.json { };
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  home = config.home.homeDirectory;

  # Chromium's user data dir, and Ardia's config folder (docs/config.md).
  # Paths relative to $HOME, as home.file wants them.
  dataDir =
    if isDarwin then
      "Library/Application Support/com.ardia.browser/Chromium"
    else
      lib.removePrefix "${home}/" "${config.xdg.configHome}/ardia";
  configDir = if isDarwin then ".config/ardia" else "${dataDir}/config";

  colors = [
    "plum"
    "blue"
    "purple"
    "pink"
    "red"
    "orange"
    "yellow"
    "green"
    "neutral"
  ];

  extensionType = types.coercedTo types.str (id: { inherit id; }) (
    types.submodule {
      options = {
        id = mkOption {
          type = types.strMatching "[a-p]{32}";
          description = "Extension id, from its Chrome Web Store URL.";
        };
        updateUrl = mkOption {
          type = types.str;
          default = "https://clients2.google.com/service/update2/crx";
          description = "Update manifest URL. Ignored when crxPath is set.";
        };
        crxPath = mkOption {
          type = types.nullOr types.path;
          default = null;
          description = "Local .crx to install instead of downloading it. Needs version.";
        };
        version = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Version of the .crx at crxPath.";
        };
      };
    }
  );

  spaceType = types.submodule {
    options = {
      color = mkOption {
        type = types.nullOr (types.enum colors);
        default = null;
        description = "Space colour.";
      };
      icon = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "💼";
        description = "An emoji.";
      };
      default = mkOption {
        type = types.bool;
        default = false;
        description = "Open new windows in this space.";
      };
      shareDataWith = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = ''
          Another declared space whose cookies, history and extensions this one shares.
          Applied at creation only: Ardia can't change it afterwards.
        '';
      };
      shareTopApps = mkOption {
        type = types.nullOr types.bool;
        default = null;
        description = "Share Top Apps with the default space.";
      };
      pinnedCollapsed = mkOption {
        type = types.nullOr types.bool;
        default = null;
        description = "Fold the pinned area.";
      };
      syncTabs = mkOption {
        type = types.nullOr types.bool;
        default = null;
        description = "Sync the space's open tabs.";
      };
      extensions = mkOption {
        type = types.listOf (types.strMatching "[a-p]{32}");
        default = [ ];
        description = ''
          Chrome Web Store ids this space should have. A missing one opens its
          store page once; you click Add. Not removed when dropped from the list.
        '';
      };
    };
  };

  syncSpec = json.generate "ardia-spaces.json" {
    order = cfg.spaceOrder;
    spaces = cfg.spaces;
  };
  syncScript = pkgs.writeShellApplication {
    name = "ardia-sync";
    runtimeInputs = [
      pkgs.jq
      pkgs.coreutils
      pkgs.gnugrep
    ];
    # No errexit: one failed change mustn't stop the others.
    bashOptions = [
      "nounset"
      "pipefail"
    ];
    text = builtins.readFile ../sync/ardia-sync.sh;
  };
  # Self-contained: hook programs don't inherit the runner's environment.
  syncHook = pkgs.writeShellScript "ardia-sync-hook" ''
    ARDIA_CLI=${lib.escapeShellArg cfg.sync.cli} exec ${syncScript}/bin/ardia-sync ${syncSpec}
  '';

  hooks =
    let
      own = if cfg.hooks == null then { } else cfg.hooks;
    in
    own
    // {
      hooks =
        (own.hooks or [ ])
        ++ lib.optional cfg.sync.enable {
          name = "nix-ardia-sync";
          on = "app.launched";
          run = [ "${syncHook}" ];
        };
    };
  hasProgramHooks = lib.any (h: h ? run) hooks.hooks;

  extensionFile = ext: {
    name = "${dataDir}/External Extensions/${ext.id}.json";
    value.text = builtins.toJSON (
      if ext.crxPath != null then
        {
          external_crx = ext.crxPath;
          external_version = ext.version;
        }
      else
        { external_update_url = ext.updateUrl; }
    );
  };
in
{
  options.programs.ardia = {
    enable = mkEnableOption "Ardia, a Chromium browser";

    package = mkOption {
      type = types.nullOr types.package;
      # Built with the consumer's pkgs (and overlays), not a second nixpkgs.
      default = if isDarwin then null else pkgs.ardia or (pkgs.callPackage ../package.nix { });
      defaultText = literalExpression "pkgs.ardia (or this flake's package.nix) on Linux, null on macOS";
      description = ''
        Ardia package. null manages the configuration only, for an Ardia
        installed another way (the Homebrew cask on macOS, where Ardia updates
        itself with Sparkle and can't live in the read-only store).
      '';
    };

    finalPackage = mkOption {
      type = types.nullOr types.package;
      readOnly = true;
      description = "The package with commandLineArgs applied (null when package is null).";
    };

    commandLineArgs = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "--ozone-platform=wayland"
        "--enable-features=VaapiVideoDecoder"
      ];
      description = "Chromium flags. Linux only: a Finder-launched app never sees them.";
    };

    extensions = mkOption {
      type = types.listOf extensionType;
      default = [ ];
      example = literalExpression ''
        [
          "ghmbeldphafepmbegfdlkpapadhbakde" # Proton Pass
          { id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"; crxPath = ./my.crx; version = "1.0"; }
        ]
      '';
      description = ''
        Extensions Chromium installs in every space at next launch
        (External Extensions). For per-space extensions use spaces.<name>.extensions.
      '';
    };

    dictionaries = mkOption {
      type = types.listOf types.package;
      default = [ ];
      example = literalExpression "[ pkgs.hunspellDictsChromium.en_US ]";
      description = "Spell-check dictionaries (packages with passthru.dictFileName).";
    };

    nativeMessagingHosts = mkOption {
      type = types.listOf types.package;
      default = [ ];
      example = literalExpression "[ pkgs.kdePackages.plasma-browser-integration ]";
      description = "Packages whose etc/chromium/native-messaging-hosts/*.json Ardia should see.";
    };

    settings = mkOption {
      inherit (json) type;
      default = { };
      example = literalExpression ''
        { tabLayout = "top"; shortcuts.newTab = "cmd+t"; launchActions = [ "newTab" ]; }
      '';
      description = ''
        config.json's settings: the keys Ardia's config allowlist takes
        (docs/config.md). Unknown keys are reported by Ardia and ignored.
      '';
    };

    theme = mkOption {
      type = types.nullOr (types.strMatching "[a-z0-9][a-z0-9_-]*");
      default = null;
      description = "Active theme: a name from themes, or one already in the config folder.";
    };

    themes = mkOption {
      type = types.attrsOf json.type;
      default = { };
      description = "Themes, written to themes/<name>.json (docs/config.md › Themes).";
    };

    hooks = mkOption {
      type = types.nullOr json.type;
      default = null;
      description = "hooks.json: automation hooks (docs/automation.md).";
    };

    plugins = mkOption {
      type = types.attrsOf types.path;
      default = { };
      example = literalExpression "{ my-plugin = ./plugins/my-plugin; }";
      description = ''
        Plugin folders, by name (the name must match their plugin.json).
        macOS only for now: Linux Ardia doesn't load plugins yet.
      '';
    };

    spaces = mkOption {
      type = types.attrsOf spaceType;
      default = { };
      example = literalExpression ''
        {
          Personal = { color = "green"; icon = "🏠"; default = true; };
          Work = { color = "blue"; icon = "💼"; extensions = [ "nhdogjmejiglipccpnnnanhbledajbpd" ]; };
        }
      '';
      description = ''
        Spaces (Ardia profiles), applied by ardia-sync through the control
        socket while Ardia runs. Needs Settings › Advanced › Command line on.
        Spaces are created and updated, never deleted.
      '';
    };

    spaceOrder = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Sidebar order of declared spaces; others follow in their current order.";
    };

    sync = {
      enable = mkOption {
        type = types.bool;
        default = cfg.spaces != { };
        defaultText = literalExpression "config.programs.ardia.spaces != { }";
        description = ''
          Apply spaces when Ardia starts (a hooks.json `app.launched` hook, run
          by Ardia's hooks runner) and at each home-manager activation.
        '';
      };
      cli = mkOption {
        type = types.str;
        default =
          if cfg.finalPackage != null then lib.getExe cfg.finalPackage else "${home}/.local/bin/ardia";
        defaultText = literalExpression ''"''${finalPackage}/bin/ardia", or ~/.local/bin/ardia (installed by Ardia) on macOS'';
        description = "The ardia command ardia-sync and the hooks runner use.";
      };
    };

    hooksRunner.enable = mkOption {
      type = types.bool;
      default = hasProgramHooks;
      defaultText = literalExpression "true when a hook runs a program (sync.enable included)";
      description = ''
        Run Ardia's hooks runner (`ardia hooks run`) as a user service, as
        `ardia hooks install` would, but declared. It serves hooks that run
        programs; it waits for Ardia and reconnects on its own.
      '';
    };
  };

  config = mkIf cfg.enable (
    lib.mkMerge [
      {
        programs.ardia.finalPackage =
          if cfg.package == null then
            null
          else
            cfg.package.override { commandLineArgs = lib.escapeShellArgs cfg.commandLineArgs; };

        assertions = [
          {
            assertion = lib.count (s: s.default) (lib.attrValues cfg.spaces) <= 1;
            message = "programs.ardia.spaces: at most one space can be default.";
          }
          {
            assertion = lib.all (n: cfg.spaces ? ${n}) cfg.spaceOrder;
            message = "programs.ardia.spaceOrder names a space not in programs.ardia.spaces.";
          }
          {
            assertion = lib.all (s: s.shareDataWith == null || cfg.spaces ? ${s.shareDataWith}) (
              lib.attrValues cfg.spaces
            );
            message = "programs.ardia.spaces.<name>.shareDataWith names a space not in programs.ardia.spaces.";
          }
          {
            assertion = lib.all (e: e.crxPath == null || e.version != null) cfg.extensions;
            message = "programs.ardia.extensions: crxPath needs version.";
          }
        ];

        warnings =
          lib.optional (
            isDarwin && cfg.commandLineArgs != [ ]
          ) "programs.ardia.commandLineArgs: ignored on macOS (no wrapper for a Finder-launched app)."
          ++ lib.optional (
            !isDarwin && cfg.plugins != { }
          ) "programs.ardia.plugins: Ardia on Linux doesn't load plugins yet.";

        home.packages = lib.optional (cfg.finalPackage != null) cfg.finalPackage;

        home.file = lib.mkMerge [
          (lib.listToAttrs (map extensionFile cfg.extensions))

          (lib.listToAttrs (
            map (d: {
              name = "${dataDir}/Dictionaries/${d.passthru.dictFileName}";
              value.source = d;
            }) cfg.dictionaries
          ))

          (mkIf (cfg.nativeMessagingHosts != [ ]) {
            # Linked file by file: Ardia keeps its own files in this folder.
            "${dataDir}/NativeMessagingHosts" = {
              source = "${
                pkgs.symlinkJoin {
                  name = "ardia-native-messaging-hosts";
                  paths = cfg.nativeMessagingHosts;
                }
              }/etc/chromium/native-messaging-hosts";
              recursive = true;
            };
          })

          (mkIf (cfg.settings != { } || cfg.theme != null) {
            "${configDir}/config.json".source = json.generate "ardia-config.json" {
              "$schema" = "./config.schema.json";
              inherit (cfg) theme settings;
            };
          })

          (lib.mapAttrs' (name: theme: {
            name = "${configDir}/themes/${name}.json";
            value.source = json.generate "ardia-theme-${name}.json" theme;
          }) cfg.themes)

          (mkIf (hooks.hooks != [ ] || cfg.hooks != null) {
            "${configDir}/hooks.json".source = json.generate "ardia-hooks.json" hooks;
          })

          # The folder is a symlink, plugin.json a regular file in it: Ardia
          # refuses a symlinked manifest but follows a symlinked folder.
          (lib.mapAttrs' (name: src: {
            name = "${configDir}/plugins/${name}";
            value.source = src;
          }) cfg.plugins)
        ];
      }

      (mkIf cfg.sync.enable {
        # Ardia may be closed during activation: the script then says so and skips.
        home.activation.ardiaSync = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${syncHook} || true
        '';
      })

      (mkIf cfg.hooksRunner.enable (
        let
          runner = [
            cfg.sync.cli
            "hooks"
            "run"
          ];
        in
        {
          launchd.agents.ardia-hooks = mkIf isDarwin {
            enable = true;
            config = {
              ProgramArguments = runner ++ [
                "--log"
                "${home}/Library/Logs/ardia-hooks.log"
              ];
              RunAtLoad = true;
              # Exits 0 only when told to stop; restart it otherwise.
              KeepAlive.SuccessfulExit = false;
              ProcessType = "Background";
            };
          };
          systemd.user.services.ardia-hooks = mkIf (!isDarwin) {
            Unit.Description = "Ardia hooks runner";
            Service = {
              Type = "exec";
              ExecStart = lib.escapeShellArgs runner;
              Environment = [ "ARDIA_CONFIG_HOME=${config.xdg.configHome}" ];
              Restart = "on-failure";
              RestartSec = 10;
            };
            Install.WantedBy = [ "default.target" ];
          };
        }
      ))
    ]
  );
}
