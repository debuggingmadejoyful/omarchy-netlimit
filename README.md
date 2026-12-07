# Net Limit

An Omarchy bar widget that caps download and upload speed on the active network interface. Left click opens the rate picker. Right click turns the cap on or off and remembers the last rates.

## Install

```
omarchy plugin add https://github.com/debuggingmadejoyful/omarchy-netlimit --enable
~/.config/omarchy/plugins/debuggingmadejoyful.netlimit/install.sh
```

The first command adds the widget. It can show status but cannot change anything until the second command has run.

`install.sh` asks for sudo once. It copies the helper to `/usr/local/bin/omarchy-netlimit` as root, adds a sudoers rule for your user in `/etc/sudoers.d/omarchy-netlimit`, and puts the widget in the right section of the bar. It changes nothing else.

Run `install.sh` again after `omarchy plugin update`. It turns any active limit off before replacing the helper. The root copy of the helper is not updated by the plugin update, and the widget tells you when the two no longer match.

## How it works

The widget does not run as root. All changes go through one helper script, `system/omarchy-netlimit`, with three commands:

```
omarchy-netlimit status
sudo omarchy-netlimit set <down-kbit> <up-kbit>
sudo omarchy-netlimit off
```

The sudoers rule allows only `set` with two numbers of up to eight digits, and `off`. The helper checks the rates again itself and accepts 0, meaning no cap in that direction, or 256 kbit/s to 10 Gbit/s. `status` needs no privileges.

Upload is shaped with a `cake` qdisc on the interface that carries the default route. Download is shaped by redirecting incoming traffic to an IFB device, `ifb-netlimit`, and putting `cake` on that. `off` removes both and deletes the IFB device, and the kernel puts its default qdisc back.

## What it will and will not do

The cap applies to everything on the interface, including traffic to other machines on your local network.

Only the interface with the default route is shaped. If the route moves, for example from Wi-Fi to Ethernet or onto a VPN that takes over the default route, the widget says so and asks you to turn the limit off and on again.

The helper replaces the kernel's default qdisc and nothing else. If the interface already has a root qdisc or an ingress qdisc that you or another tool set up, or a device named `ifb-netlimit` already exists, the helper refuses and leaves it alone.

The helper records what it creates in `/run/omarchy-netlimit/active`: the interface, whether it added the upload qdisc and the ingress qdisc, and the kernel index of its IFB device. `off` reads that record and removes only those things, after checking each one still matches. It never scans other interfaces, and it does not treat a matching qdisc handle or device name as its own. If the record is missing, `off` removes nothing.

The cap does not survive a reboot. The last rates are kept in `/var/lib/omarchy-netlimit/last`, so right click brings them back.

## Settings

`unit` switches the display between Mbit/s and MB/s.

## Requirements

- `iproute2` with `tc`
- a kernel with the `sch_cake` and `ifb` modules
- `sudo` 1.9.10 or newer, which the sudoers rule needs for its argument pattern
- `bash`

Omarchy ships all four.

## Tests

`test/run.sh` runs the helper inside a private network namespace against dummy interfaces. It needs no root and does not touch the real network.

## Uninstall

```
~/.config/omarchy/plugins/debuggingmadejoyful.netlimit/uninstall.sh
omarchy plugin remove debuggingmadejoyful.netlimit
```

The first command turns the cap off and removes the helper, the sudoers rule and the saved state. The second removes the widget.

## Upgrading from 0.4

The plugin id changed from `dovijoel.netlimit` to `debuggingmadejoyful.netlimit`. Remove the old plugin with `omarchy plugin remove dovijoel.netlimit`, then follow Install above. The helper and your saved rates stay in place.

## Licence

MIT. See `LICENSE`.
