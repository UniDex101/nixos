{ pkgs, ... }:

{
  users.users."redacted" = {
    isNormalUser = true;
    description = "redacted";
    shell = pkgs.fish;
    extraGroups = [ "networkmanager" "wheel" "input" "ydotool" "libvirtd" "kvm" "uinput" ];
    packages = with pkgs; [
      scanmem
      ydotool
      pipes
      cmatrix
      cava
      lavat
      cbonsai
      tty-clock
      hollywood
      genact
      gping
      lolcat
      rig
      ani-cli # ANIME
    ];
  };
  programs.ydotool.enable = true; # Enable the daemon
}
