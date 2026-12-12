{ inputs, config, pkgs, lib, ... }:

let
  sddm-theme = inputs.silentSDDM.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
    theme = "default"; # or "catppuccin-mocha" / "rei" / etc.
  };
in
{
  # Disable greetd if Nixarchy enabled it
  services.greetd.enable = lib.mkForce false;

  # Enable X11 & KDE Plasma 6
  services.xserver.enable = true;
  services.desktopManager.plasma6.enable = true;
  programs.niri.enable = true;

  # Re-enable SDDM on Wayland with SilentSDDM
  services.displayManager.sddm = {
    enable = lib.mkForce true;
    wayland.enable = true;
    package = lib.mkForce pkgs.kdePackages.sddm;
    theme = sddm-theme.pname;
    extraPackages = sddm-theme.propagatedBuildInputs;
    settings.General.GreeterEnvironment = "QML2_IMPORT_PATH=${sddm-theme}/share/sddm/themes/${sddm-theme.pname}/components/,QT_IM_MODULE=qtvirtualkeyboard";
  };

  # Default to Plasma so rebuilds don't yank you into an unconfigured Hyprland
  services.displayManager.defaultSession = lib.mkForce "plasma";

  environment.systemPackages = [ sddm-theme ];
}
