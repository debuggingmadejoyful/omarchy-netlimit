# Net Limit

An Omarchy bar widget that caps download and upload speed on the active network interface. Left click opens the rate picker. Right click turns the cap on or off and remembers the last rates.

It is useful when one machine is taking the whole connection, for example during a large download while someone else is on a call.

## Install

```
git clone https://github.com/debuggingmadejoyful/omarchy-netlimit ~/.config/omarchy/plugins/dovijoel.netlimit
~/.config/omarchy/plugins/dovijoel.netlimit/install.sh
```

`install.sh` asks for sudo once. It copies the helper to `/usr/local/bin/omarchy-netlimit`, adds a sudoers rule for your user, and puts the widget in the right section of the bar.

## How it works

The widget does not run as root. All changes go through one helper script, `system/omarchy-netlimit`, with three commands:

```
omarchy-netlimit status
sudo omarchy-netlimit set <down-kbit> <up-kbit>
sudo omarchy-netlimit off
```

The sudoers rule allows only `set` with two numbers of up to eight digits, and `off`. The helper checks the rates again itself and accepts 0, meaning no cap in that direction, or 256 kbit/s to 10 Gbit/s.

Upload is shaped with a `cake` qdisc on the interface that carries the default route. Download is shaped by redirecting incoming traffic to an IFB device, `ifb-netlimit`, and putting `cake` on that. `off` removes both and deletes the IFB device.

The cap applies to the interface that had the default route when you set it. If the route moves, for example from Wi-Fi to Ethernet, the widget says so and asks you to turn the limit off and on again.

The cap does not survive a reboot. The last rates are kept in `/var/lib/omarchy-netlimit/last`, so right click brings them back.

## Settings

`unit` switches the display between Mbit/s and MB/s.

## Requirements

`iproute2` with `tc`, and a kernel with the `sch_cake` and `ifb` modules. Stock Arch kernels have both.

## Uninstall

```
~/.config/omarchy/plugins/dovijoel.netlimit/uninstall.sh
```

This turns the cap off and removes the helper, the sudoers rule and the saved state. Then delete the `dovijoel.netlimit` entry from `bar.layout` in `~/.config/omarchy/shell.json` and delete the plugin folder.

## Licence

MIT. See `LICENSE`.
