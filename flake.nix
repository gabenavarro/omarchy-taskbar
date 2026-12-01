{
  description = "Windows 10-inspired slim taskbar and Task View for Omarchy, Hyprland, Niri, Sway, and Wayland";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      version = "1.0.0";
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in {
      packages = forAllSystems (pkgs:
        let
          pkg = pkgs.stdenvNoCC.mkDerivation {
            pname = "omarchy-taskbar";
            inherit version;
            src = self;

            nativeBuildInputs = [ pkgs.makeWrapper ];
            buildInputs = [ pkgs.bash ];

            dontBuild = true;

            installPhase = ''
              runHook preInstall
              make DESTDIR="$out" PREFIX="" install
              patchShebangs "$out/bin/omarchy-taskbar" "$out/share/omarchy-taskbar/scripts/reorder-workspaces.sh"
              wrapProgram "$out/bin/omarchy-taskbar" \
                --set OMARCHY_TASKBAR_SHARE_DIR "$out/share/omarchy-taskbar" \
                ${pkgs.lib.optionalString (pkgs ? quickshell) "--prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.quickshell ]}"}
              runHook postInstall
            '';

            meta = with pkgs.lib; {
              description = "Windows 10-inspired slim taskbar & Task View for Omarchy and Wayland compositors";
              homepage = "https://github.com/gabenavarro/omarchy-taskbar";
              license = licenses.mit;
              platforms = platforms.linux;
              mainProgram = "omarchy-taskbar";
            };
          };
        in {
          default = pkg;
          omarchy-taskbar = pkg;
        });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${self.packages.${pkgs.system}.default}/bin/omarchy-taskbar";
        };
      });

      checks = forAllSystems (pkgs: {
        unit-tests = pkgs.runCommand "omarchy-taskbar-tests" {
          nativeBuildInputs = [ pkgs.nodejs ];
        } ''
          cp -r ${self} src
          chmod -R u+w src
          cd src
          node --test tests/whitebox/*.test.mjs tests/blackbox/*.test.mjs
          touch "$out"
        '';
      });

      homeManagerModules.default = { config, lib, pkgs, ... }:
        let
          cfg = config.programs.omarchy-taskbar;
          jsonFormat = pkgs.formats.json { };
          configPayload = lib.filterAttrs (_: v: v != null) {
            pinned = cfg.pinned;
            accentMode = cfg.accentMode;
            customAccentColor = if cfg.customAccentColor != "" then cfg.customAccentColor else null;
            workspaceNames = if cfg.workspaceNames != { } then cfg.workspaceNames else null;
            backend = if cfg.backend != "auto" then cfg.backend else null;
          };
        in {
          options.programs.omarchy-taskbar = {
            enable = lib.mkEnableOption "omarchy-taskbar slim taskbar and Task View";

            package = lib.mkOption {
              type = lib.types.package;
              default = self.packages.${pkgs.system}.default;
              description = "The omarchy-taskbar package to install.";
            };

            installOmarchyPlugin = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Copy plugin files (without symlinks) to ~/.config/omarchy/plugins/gabenavarro.taskbar.";
            };

            backend = lib.mkOption {
              type = lib.types.enum [ "auto" "hyprland" "niri" "sway" "wayland" ];
              default = "auto";
              description = "Compositor backend adapter override.";
            };

            pinned = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [
                "org.gnome.Nautilus"
                "firefox"
                "chromium"
                "com.mitchellh.ghostty"
              ];
              description = "Pinned desktop entry IDs shown on the taskbar.";
            };

            accentMode = lib.mkOption {
              type = lib.types.enum [ "wallpaper" "theme" "neutral" "custom" ];
              default = "wallpaper";
              description = "Accent color source for active slots, hover previews, and Task View.";
            };

            customAccentColor = lib.mkOption {
              type = lib.types.str;
              default = "";
              description = "Hex color (#RRGGBB) when accentMode is set to custom.";
            };

            workspaceNames = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              default = { };
              description = "Optional custom workspace titles keyed by workspace slot ID.";
            };
          };

          config = lib.mkIf cfg.enable {
            home.packages = [ cfg.package ];

            xdg.configFile."omarchy/taskbar.json" = {
              source = jsonFormat.generate "omarchy-taskbar.json" configPayload;
            };

            # Copy plugin files without symlinks so `omarchy plugin validate`
            # and PluginRegistry trust checks pass cleanly.
            home.activation.installOmarchyTaskbarPlugin = lib.mkIf cfg.installOmarchyPlugin (
              lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                plugin_dest="${config.xdg.configHome}/omarchy/plugins/gabenavarro.taskbar"
                rm -rf "$plugin_dest"
                mkdir -p "$(dirname "$plugin_dest")"
                cp -rL "${cfg.package}/share/omarchy-taskbar" "$plugin_dest"
                chmod -R u+rwX,go+rX,go-w "$plugin_dest"
              ''
            );
          };
        };
    };
}
