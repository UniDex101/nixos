{ pkgs, inputs, ... }:

{
  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Helium Browser
  programs.helium = {
    enable = true;
    flags = [
      "--ozone-platform-hint=auto"
      "--enable-features=VaapiVideoDecodeLinuxGL,VaapiVideoDecoder"
      "--enable-gpu-rasterization"
      "--enable-zero-copy"
    ];
  };

  # GAMES!
  programs.steam.gamescopeSession.enable = true;
  programs.steam = {
    enable                                 = true;
    remotePlay.openFirewall                = true;
    dedicatedServer.openFirewall           = true;
    localNetworkGameTransfers.openFirewall = true;
  };

  # Remove KDE bloat
  environment.plasma6.excludePackages = with pkgs.kdePackages; [
    discover
    kwrited
  ];

  # System-wide packages
  environment.systemPackages = [
    (inputs.tagstudio.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (_: {
      dontCheckRuntimeDeps = true;
    }))
    inputs.antigravity.packages.${pkgs.stdenv.hostPlatform.system}.antigravity-fhs
  ] ++ (with pkgs; [
    # System packages
    zip
    p7zip
    android-tools
    git
    wget
    curl
    pipewire
    wireplumber
    nerd-fonts.jetbrains-mono
    steam-run
    python3
    appimage-run

    # Hyprland / desktop
    hyprshot
    grimblast
    brightnessctl
    playerctl
    mission-center
    lyra-cursors
    bibata-cursors

    # Development
    rustup
    uv
    pypy3
    pkg-config
    alsa-lib.dev
    udev.dev
    gcc
    gnumake
    nodejs

    ## JDK bullshit
    jdk21
    jdk25
    jdk8

    # Utilities
    btop
    htop
    tree
    ffmpeg
    ripgrep
    unrar
    fastfetch
    nano

    # AUDIO
    qpwgraph
    piper-tts
    portaudio
  ]);

  # JDK bullshit
  programs.java = {
    enable = true;
    package = pkgs.jdk25;
  };

  # Postgres
  services.postgresql = {
    enable = true;
    authentication = pkgs.lib.mkOverride 10 ''
    local all all trust
    host  all all 127.0.0.1/32 trust
    host  all all ::1/128 trust
    '';
  };

  # Flatpak
  services.flatpak.enable = true;

  # AppImages and PyPI wheel compatibility (nix-ld)
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    udev
    portaudio

    # Core C/C++ runtime
    stdenv.cc.cc
    glibc
    zlib

    # Common Desktop & GUI
    libxkbcommon
    glib
    gtk3
    dbus
    fontconfig
    freetype

    # X11 & Wayland
    xorg.libX11
    xorg.libXcursor
    xorg.libXrandr
    xorg.libXinerama
    xorg.libXi
    xorg.libxcb
    xorg.libXcomposite
    xorg.libXdamage
    xorg.libXext
    xorg.libXfixes
    xorg.libXrender
    wayland

    # Graphics & Sound
    libGL
    libglvnd
    vulkan-loader
    alsa-lib
    pulseaudio
    libogg
    libvorbis

    # Networking & Security
    openssl
    curl
    nspr
    nss
  ];

  # Shell
  programs.fish.enable = true;

  # NPM & Editor
  environment.variables = {
    NPM_CONFIG_PREFIX = "$HOME/.npm-global";
    EDITOR = "nano";
  };

  environment.sessionVariables = {
    PATH = [ "$HOME/.npm-global/bin" ];
  };

  # Ydotool
  programs.ydotool.enable = true;

  # Fonts
  fonts.packages = with pkgs; [
    maple-mono.variable
    maple-mono.truetype-autohint
    maple-mono.truetype
    maple-mono.opentype
    maple-mono.woff2
    maple-mono.NF
    maple-mono.NF-unhinted
    maple-mono.CN
    maple-mono.CN-unhinted
    maple-mono.NF-CN
    maple-mono.NF-CN-unhinted
    maple-mono.NL-Variable
    maple-mono.NL-TTF-AutoHint
    maple-mono.NL-TTF
    maple-mono.NL-OTF
    maple-mono.NL-Woff2
    maple-mono.NL-NF
    maple-mono.NL-NF-unhinted
    maple-mono.NL-CN
    maple-mono.NL-CN-unhinted
    maple-mono.NL-NF-CN
    maple-mono.NL-NF-CN-unhinted
    maple-mono.Normal-Variable
    maple-mono.Normal-TTF-AutoHint
    maple-mono.Normal-TTF
    maple-mono.Normal-OTF
    maple-mono.Normal-Woff2
    maple-mono.Normal-NF
    maple-mono.Normal-NF-unhinted
    maple-mono.Normal-CN
    maple-mono.Normal-CN-unhinted
    maple-mono.Normal-NF-CN
    maple-mono.Normal-NF-CN-unhinted
    maple-mono.NormalNL-Variable
    maple-mono.NormalNL-TTF-AutoHint
    maple-mono.NormalNL-TTF
    maple-mono.NormalNL-OTF
    maple-mono.NormalNL-Woff2
    maple-mono.NormalNL-NF
    maple-mono.NormalNL-NF-unhinted
    maple-mono.NormalNL-CN
    maple-mono.NormalNL-CN-unhinted
    maple-mono.NormalNL-NF-CN
    maple-mono.NormalNL-NF-CN-unhinted
  ];
}
