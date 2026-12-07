#!/bin/bash
set -euo pipefail
PATH=/usr/bin:/usr/sbin

user=${1:-}
if [[ ! $user =~ ^[A-Za-z_][A-Za-z0-9_.-]{0,31}$ ]] || ! id "$user" >/dev/null 2>&1; then
  echo "install-root.sh needs the name of an existing user, got '$user'" >&2
  exit 2
fi
if ((EUID != 0)); then
  echo "Run as root" >&2
  exit 1
fi

source_dir=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
helper=/usr/local/bin/omarchy-netlimit
rule=/etc/sudoers.d/omarchy-netlimit
staged=$(mktemp)
trap 'rm -f "$staged"' EXIT

if [[ -x $helper ]]; then
  "$helper" off >/dev/null 2>&1 || true
fi
install -D -o root -g root -m 0755 "$source_dir/omarchy-netlimit" "$helper"
install -d -o root -g root -m 0755 /var/lib/omarchy-netlimit

printf '%s ALL=(root) NOPASSWD: %s ^set [0-9]{1,8} [0-9]{1,8}$, %s off\n' "$user" "$helper" "$helper" >"$staged"
visudo -cf "$staged" >/dev/null
install -o root -g root -m 0440 "$staged" "$rule"
echo "Installed $helper and $rule for $user"
