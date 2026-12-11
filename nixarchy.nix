{ ... }:

{
  programs.nixarchy = {
    enable = true;
    user = "redacted";
  };

  home-manager.users.redacted.home.stateVersion = "26.05";
}
