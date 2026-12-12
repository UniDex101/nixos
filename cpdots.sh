#!/usr/bin/env bash
set -euo pipefail

DEST="$HOME/Projects/nixos-dots"
SRC="/etc/nixos"

# Remove existing .nix files in the destination
rm -f "$DEST"/*.nix

# Copy configuration files from /etc/nixos
sudo cp -r "$SRC"/* "$DEST"/

# Fix ownership
sudo chown -R "$USER":"$(id -gn)" "$DEST"/

# Remove machine-specific and lock files
rm -f "$DEST/hardware-configuration.nix" "$DEST/flake.lock"

echo "NixOS configuration synced to $DEST"
