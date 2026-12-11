{ config, pkgs, ... }:

{
  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable      = true;

  services.pipewire = {
    enable            = true;
    alsa.enable       = true;
    alsa.support32Bit = true;
    pulse.enable      = true;

    extraConfig.pipewire."99-virtual-mic.conf" = {
      "context.modules" = [
        {
          name = "libpipewire-module-loopback";
          args = {
            "node.description" = "Virtual Microphone";
            "capture.props" = {
              "node.name" = "virtual_mic_sink";
              "node.description" = "Virtual Microphone Sink (TTS Input)";
              "media.class" = "Audio/Sink";
              "audio.position" = [ "FL" "FR" ];
            };
            "playback.props" = {
              "node.name" = "virtual_mic";
              "node.description" = "Virtual Microphone (Mic Output)";
              "media.class" = "Audio/Source";
              "audio.position" = [ "FL" "FR" ];
            };
          };
        }
      ];
    };
  };
}
