#!/bin/bash
set -euo pipefail

plugin_dir=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
sudo "$plugin_dir/system/install-root.sh" "$(id -un)"
omarchy bar put debuggingmadejoyful.netlimit --section right
