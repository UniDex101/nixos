{ pkgs, ... }:

{
  # Enable KVM / libvirtd virtualization
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      runAsRoot = true;
      swtpm.enable = true; # Needed for software TPM 2.0 (Windows 11)
    };
  };

  # Enable SPICE USB Redirection (crucial for passing USB peripherals)
  virtualisation.spiceUSBRedirection.enable = true;

  # GUI frontend and viewer packages
  programs.virt-manager.enable = true;
  environment.systemPackages = with pkgs; [
    virt-viewer
    spice-gtk
    virtio-win # virtio storage/network drivers ISO
  ];
}
