#!/bin/bash
set -uo pipefail

here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
helper="$here/../system/omarchy-netlimit"

if [[ ${1:-} != --inside ]]; then
  unprivileged_rc=0
  "$helper" set 1000 1000 >/dev/null 2>&1 || unprivileged_rc=$?
  if ((EUID != 0 && unprivileged_rc != 1)); then
    echo "  FAIL  set without root should exit 1, got $unprivileged_rc"
    exit 1
  fi
  echo "  ok    set without root is refused"
  exec unshare -Urnm "$0" --inside
fi

mount -t sysfs none /sys
mount -t tmpfs none /run
mount -t tmpfs none /var/lib
ip link add wan0 type dummy
ip link set wan0 up
ip addr add 10.9.9.1/24 dev wan0
ip route add default via 10.9.9.2 dev wan0
ip link add lan0 type dummy
ip link set lan0 up

pass=0
fail=0

check() {
  local label=$1
  shift
  if "$@"; then
    echo "  ok    $label"
    pass=$((pass + 1))
  else
    echo "  FAIL  $label"
    fail=$((fail + 1))
  fi
}

status_field() {
  "$helper" status | jq -r ".$1"
}

egress_capped() {
  tc qdisc show dev "$1" root | grep -q '^qdisc cake 4e4c: '
}

ifb_exists() {
  [[ -e /sys/class/net/ifb-netlimit ]]
}

reset_network() {
  "$helper" off >/dev/null 2>&1
  rm -f /run/omarchy-netlimit/active
  tc qdisc del dev wan0 root 2>/dev/null
  tc qdisc del dev wan0 ingress 2>/dev/null
  tc qdisc del dev lan0 ingress 2>/dev/null
  ip link del ifb-netlimit2 2>/dev/null
  return 0
}

echo "Apply and clear"
check "set both directions succeeds" "$helper" set 2000 1000
check "upload cake is on the default route interface" egress_capped wan0
check "download IFB device exists" ifb_exists
check "download cake is on the IFB device" egress_capped ifb-netlimit
check "status reports limited" test "$(status_field limited)" = true
check "status reports the rates" test "$(status_field down) $(status_field up)" = "2000 1000"
check "status reports the interface" test "$(status_field iface)" = wan0
check "off succeeds" "$helper" off
check "off removes the upload cake" bash -c "! tc qdisc show dev wan0 root | grep -q 'cake 4e4c:'"
check "off removes the IFB device" bash -c "! test -e /sys/class/net/ifb-netlimit"
check "off removes the ingress qdisc it added" bash -c "! tc qdisc show dev wan0 | grep -q ingress"
check "status reports not limited" test "$(status_field limited)" = false
check "last rates are remembered" test "$(status_field lastDown) $(status_field lastUp)" = "2000 1000"

echo "One direction"
check "upload-only set succeeds" "$helper" set 0 800
check "upload-only creates no IFB device" bash -c "! test -e /sys/class/net/ifb-netlimit"
reset_network
check "download-only set succeeds" "$helper" set 800 0
check "download-only leaves the root qdisc alone" bash -c "! tc qdisc show dev wan0 root | grep -q 'cake 4e4c:'"
reset_network

echo "Rate validation"
for bad in "100 1000" "1000 100" "abc 1000" "1000 -5" "100000000 1000" "1000" "1000 1000 1000" "1e3 1000" "0x400 1000"; do
  read -r -a words <<<"$bad"
  rc=0
  "$helper" set "${words[@]}" >/dev/null 2>&1 || rc=$?
  check "set $bad is rejected with usage" test "$rc" = 2
done
check "nothing was applied by rejected rates" bash -c "! tc qdisc show dev wan0 root | grep -q 'cake 4e4c:'"
check "leading zeros are decimal" "$helper" set 0001000 0000500
check "leading zeros give the right rate" test "$(status_field down) $(status_field up)" = "1000 500"
reset_network

echo "Qdiscs that belong to someone else"
tc qdisc add dev wan0 root handle 1: tbf rate 5mbit burst 32kbit latency 400ms
rc=0
"$helper" set 0 1000 >/dev/null 2>&1 || rc=$?
check "set refuses to replace a custom root qdisc" test "$rc" != 0
check "the custom root qdisc is still there" bash -c "tc qdisc show dev wan0 root | grep -q '^qdisc tbf 1: '"
"$helper" off >/dev/null 2>&1
check "off leaves the custom root qdisc alone" bash -c "tc qdisc show dev wan0 root | grep -q '^qdisc tbf 1: '"
reset_network

tc qdisc add dev wan0 handle ffff: ingress
tc filter add dev wan0 parent ffff: protocol ip matchall action police rate 50mbit burst 1m drop
rc=0
"$helper" set 1000 0 >/dev/null 2>&1 || rc=$?
check "set refuses when another ingress qdisc is present" test "$rc" != 0
check "the other ingress filter is still there" bash -c "tc filter show dev wan0 ingress | grep -q police"
"$helper" off >/dev/null 2>&1
check "off leaves the other ingress filter alone" bash -c "tc filter show dev wan0 ingress | grep -q police"
reset_network

ip link add ifb-netlimit2 type ifb
ip link set ifb-netlimit2 up
tc qdisc add dev lan0 handle ffff: ingress
tc filter add dev lan0 parent ffff: protocol all matchall action mirred egress redirect dev ifb-netlimit2
"$helper" set 1000 1000 >/dev/null 2>&1
"$helper" off >/dev/null 2>&1
check "off keeps a redirect to a similarly named device" bash -c "tc filter show dev lan0 ingress | grep -q ifb-netlimit2"
check "off keeps the similarly named device" test -e /sys/class/net/ifb-netlimit2
reset_network

echo "Resources that only look like ours"
tc qdisc add dev lan0 root handle 4e4c: cake bandwidth 7mbit
"$helper" set 1000 1000 >/dev/null 2>&1
"$helper" off >/dev/null 2>&1
check "off keeps a cake with our handle on an interface we never shaped" bash -c "tc qdisc show dev lan0 root | grep -q '^qdisc cake 4e4c: .*bandwidth 7Mbit'"
tc qdisc del dev lan0 root 2>/dev/null
reset_network

tc qdisc add dev wan0 root handle 4e4c: cake bandwidth 7mbit
rc=0
"$helper" set 0 1000 >/dev/null 2>&1 || rc=$?
check "set refuses a cake with our handle that we did not create" test "$rc" = 3
check "that cake keeps its own rate" bash -c "tc qdisc show dev wan0 root | grep -q 'bandwidth 7Mbit'"
"$helper" off >/dev/null 2>&1
check "off leaves that cake in place" bash -c "tc qdisc show dev wan0 root | grep -q 'bandwidth 7Mbit'"
check "status does not claim that cake" test "$(status_field limited)" = false
tc qdisc del dev wan0 root 2>/dev/null
reset_network

ip link add ifb-netlimit type ifb
ip link set ifb-netlimit up
foreign_ifindex=$(cat /sys/class/net/ifb-netlimit/ifindex)
rc=0
"$helper" set 1000 0 >/dev/null 2>&1 || rc=$?
check "set refuses when a device with our IFB name already exists" test "$rc" = 3
check "nothing was attached to the default interface" bash -c "! tc qdisc show dev wan0 | grep -q ingress"
"$helper" off >/dev/null 2>&1
check "off does not delete a device we did not create" test "$(cat /sys/class/net/ifb-netlimit/ifindex 2>/dev/null)" = "$foreign_ifindex"
tc qdisc add dev lan0 handle ffff: ingress
tc filter add dev lan0 parent ffff: protocol all matchall action mirred egress redirect dev ifb-netlimit
"$helper" off >/dev/null 2>&1
check "off keeps someone else's redirect to that device" bash -c "tc filter show dev lan0 ingress | grep -q 'to device ifb-netlimit)'"
tc qdisc del dev lan0 ingress 2>/dev/null
ip link del ifb-netlimit 2>/dev/null
reset_network

"$helper" set 1000 1000 >/dev/null 2>&1
ip link del ifb-netlimit
ip link add ifb-netlimit type ifb
replacement_ifindex=$(cat /sys/class/net/ifb-netlimit/ifindex)
"$helper" off >/dev/null 2>&1
check "off does not delete a device that replaced ours" test "$(cat /sys/class/net/ifb-netlimit/ifindex 2>/dev/null)" = "$replacement_ifindex"
check "off still removed our upload cake" bash -c "! tc qdisc show dev wan0 root | grep -q 'cake 4e4c:'"
ip link del ifb-netlimit 2>/dev/null
tc qdisc del dev wan0 ingress 2>/dev/null
reset_network

"$helper" set 1000 1000 >/dev/null 2>&1
rm -f /run/omarchy-netlimit/active
"$helper" off >/dev/null 2>&1
check "without its record, off removes nothing" bash -c "tc qdisc show dev wan0 root | grep -q 'cake 4e4c:' && test -e /sys/class/net/ifb-netlimit"
rc=0
"$helper" set 2000 2000 >/dev/null 2>&1 || rc=$?
check "without its record, set refuses" test "$rc" = 3
tc qdisc del dev wan0 root 2>/dev/null
tc qdisc del dev wan0 ingress 2>/dev/null
ip link del ifb-netlimit 2>/dev/null
reset_network

echo "Helper version"
check "status carries a helper version" bash -c "'$helper' status | jq -e '.version | numbers' >/dev/null"

echo "Concurrent calls"
"$helper" set 3000 3000 >/dev/null 2>&1 &
first=$!
"$helper" set 4000 4000 >/dev/null 2>&1 &
second=$!
wait "$first"
first_rc=$?
wait "$second"
second_rc=$?
check "two simultaneous sets both succeed" test "$first_rc$second_rc" = 00
check "a cap is in place afterwards" egress_capped wan0
check "the state file matches the applied rate" bash -c "tc qdisc show dev wan0 root | grep -q \"bandwidth \$(( \$('$helper' status | jq -r .up) / 1000 ))Mbit\""
reset_network

echo "Route moves"
"$helper" set 1000 1000 >/dev/null 2>&1
ip route del default
ip addr add 10.8.8.1/24 dev lan0
ip route add default via 10.8.8.2 dev lan0
check "status shows the cap on the old interface" test "$(status_field iface)" = wan0
check "status shows the new default interface" test "$(status_field defaultIface)" = lan0
check "set moves the cap to the new interface" "$helper" set 1000 1000
check "the old interface is uncapped" bash -c "! tc qdisc show dev wan0 root | grep -q 'cake 4e4c:'"
check "the new interface is capped" egress_capped lan0
reset_network

echo
echo "$pass passed, $fail failed"
((fail == 0))
