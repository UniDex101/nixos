{ pkgs, ... }:

{
  users.users."redacted" = {
    isNormalUser = true;
    description = "redacted";
    shell = pkgs.fish;
    extraGroups = [ "networkmanager" "wheel" "input" "ydotool" "libvirtd" "kvm" "uinput" ];
    packages = with pkgs; [
      kdePackages.kate
      scanmem
      ydotool
      pipes
      cmatrix
      ani-cli # ANIME
    ];
  };
  programs.ydotool.enable = true; # Enable the daemon
}
