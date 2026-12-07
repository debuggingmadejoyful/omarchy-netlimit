#!/bin/bash
set -euo pipefail

if [[ -x /usr/local/bin/omarchy-netlimit ]]; then
  sudo /usr/local/bin/omarchy-netlimit off
fi
sudo rm -f /usr/local/bin/omarchy-netlimit /etc/sudoers.d/omarchy-netlimit
sudo rm -rf /var/lib/omarchy-netlimit /run/omarchy-netlimit /run/omarchy-netlimit.lock
echo "Removed the helper. To remove the widget too, run: omarchy plugin remove debuggingmadejoyful.netlimit"
