{ config, pkgs, ... }:

let
  clickr = pkgs.rustPlatform.buildRustPackage rec {
    pname = "clickr";
    version = "0.1.1";

    src = pkgs.fetchFromGitHub {
      owner = "Wavefire5201";
      repo = "clickr";
      rev = "v${version}";
      hash = "sha256-eCrV5cUL4KRXSoMarZZd3B1PO4mpQcet8udWqI7wiTA=";
    };

    cargoHash = "sha256-/P+K4QrbSjuqNlayX/PS0ZrWy3ICyZ0laf6XhmAHKe8=";
  };
in
{
  environment.systemPackages = [
    clickr
  ];
}
