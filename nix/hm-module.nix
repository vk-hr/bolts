{ self }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.bolts;
  tomlFormat = pkgs.formats.toml { };
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.bolts;
in
{
  options.programs.bolts = {
    enable = lib.mkEnableOption "Bolts Wayland desktop shell";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "bolts.packages.\${pkgs.stdenv.hostPlatform.system}.bolts";
      description = "The Bolts package to install.";
    };

    settings = lib.mkOption {
      type = tomlFormat.type;
      default = { };
      example = lib.literalExpression ''
        {
          theme = {
            font = "Ioskeley Mono";
            font_size = 14;
          };
          services = {
            notifications = true;
            tray_watcher = true;
            polkit_agent = true;
          };
          idle = {
            dim_seconds = 120;
            lock_seconds = 300;
            lock_on_sleep = true;
          };
        }
      '';
      description = "Settings written to `$XDG_CONFIG_HOME/bolts/settings.toml`.";
    };

    systemd = {
      enable = lib.mkEnableOption "Bolts shell systemd user service";

      target = lib.mkOption {
        type = lib.types.str;
        default = "graphical-session.target";
        description = "Systemd user target to bind the Bolts shell service to.";
      };

      lockService = lib.mkEnableOption "standalone `bolts-lock.service` systemd user unit";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ];

    xdg.configFile."bolts/settings.toml" = lib.mkIf (cfg.settings != { }) {
      source = tomlFormat.generate "bolts-settings.toml" cfg.settings;
    };

    systemd.user.services.bolts = lib.mkIf cfg.systemd.enable {
      Unit = {
        Description = "Bolts Wayland desktop shell";
        PartOf = [ cfg.systemd.target ];
        After = [ cfg.systemd.target ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${lib.getExe cfg.package} run";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install = {
        WantedBy = [ cfg.systemd.target ];
      };
    };

    systemd.user.services.bolts-lock = lib.mkIf cfg.systemd.lockService {
      Unit = {
        Description = "Bolts standalone Wayland session lock screen";
        PartOf = [ cfg.systemd.target ];
        After = [ cfg.systemd.target ];
      };
      Service = {
        Type = "simple";
        ExecStart = "${lib.getExe cfg.package} lock";
        Restart = "on-failure";
        RestartSec = 1;
      };
    };
  };
}
