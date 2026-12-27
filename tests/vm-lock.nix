# The lock screen's tests in virtual machines. Nix runs them side by side.
args@{ pkgs, ... }:
pkgs.linkFarm "bolts-lock-tests" {
  # Sessions 1 to 3: locking, unlocking, sleep, and a simple custom lock screen.
  sessions = import ./vm-lock-sessions.nix args;
  # Session 4: a custom lock screen with everything, and all that can go wrong with it.
  custom = import ./vm-lock-custom.nix args;
}
