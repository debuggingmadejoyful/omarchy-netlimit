#!/bin/bash
set -euo pipefail

if [[ -x /usr/local/bin/omarchy-netlimit ]]; then
  sudo /usr/local/bin/omarchy-netlimit off
fi
sudo rm -f /usr/local/bin/omarchy-netlimit /etc/sudoers.d/omarchy-netlimit
sudo rm -rf /var/lib/omarchy-netlimit /run/omarchy-netlimit
echo "Removed the helper. Delete the dovijoel.netlimit entry from bar.layout in ~/.config/omarchy/shell.json, then delete this folder."
