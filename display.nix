{ config, pkgs, lib, ... }:

{
  programs.niri.enable = true;

  # Enable the X11 windowing system.
  services.xserver.enable = true;

  # Enable the KDE Plasma Desktop Environment (kept as login fallback).
  services.displayManager.sddm.enable    = true;
  services.displayManager.sddm.theme     = lib.mkForce "omarchy";
  services.desktopManager.plasma6.enable = true;

  services.displayManager.defaultSession = lib.mkForce "hyprland";
}
