{ self }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.bolts;
  defaultPackage = self.packages.${pkgs.stdenv.hostPlatform.system}.bolts;
in
{
  options.programs.bolts = {
    enable = lib.mkEnableOption "Bolts Wayland desktop shell and standalone lock screen";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression "bolts.packages.\${pkgs.stdenv.hostPlatform.system}.bolts";
      description = "The Bolts package to install.";
    };

    enablePam = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to configure PAM so `bolts lock` can authenticate the user.";
    };

    pamService = lib.mkOption {
      type = lib.types.str;
      default = "bolts";
      description = "PAM service name configured under `/etc/pam.d` for `bolts lock`.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    security.pam.services.${cfg.pamService} = lib.mkIf cfg.enablePam { };
  };
}
