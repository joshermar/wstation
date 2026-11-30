# wstation

A minimal [Buildroot](https://buildroot.org) image for a Raspberry Pi Zero 2 W
that turns an AHT20 temperature/humidity sensor into a tiny HTTP endpoint on
your LAN — no cloud, no accounts, no daemon written in anything heavier than
shell.

```console
$ curl http://wstation/
Temp: 21.34°C / 70.41°F
Humidity: 45.12%

$ curl http://wstation/json
{"temp": 21.34, "rhum": 45.12}
```

The whole image consists of a ~500 MB boot + rootfs, containing BusyBox, dropbear
(SSH server), ntpd, and not a whole lot else! The "application" is basically a
busybox compatible init script that runs httpd, plus one CGI script.

## What it is for

A self-hosted sensor endpoint for a home lab: something you can poll from Home
Assistant, Grafana, a cron job on another box, or a browser dashboard (the JSON
response sends `Access-Control-Allow-Origin: *`).

It's simple by design:

- bootstraps from stock Raspberry Pi firmware + an in-tree kernel
- talks to the sensor through the kernel's `hwmon` interface, not userspace I2C
- serves readings through BusyBox `httpd` + a POSIX shell CGI script
- is fully reproducible from this repo plus a `.env` file

There is no package manager and no in-place upgrade path: the kernel, BusyBox and
every package come from this repo, so changing the system means rebuilding it.

## Hardware

| Part | Notes |
|---|---|
| Raspberry Pi Zero 2 W | Cortex-A53, 512 MB RAM |
| AHT20 breakout | I2C, address `0x38`, 3.3 V |

Wiring (stock I2C-1 on the 40-pin header):

| AHT20 | Pi pin | Signal |
|---|---|---|
| VCC | 1 | 3V3 |
| GND | 9 | GND |
| SDA | 3 | GPIO2 / I2C1 SDA |
| SCL | 5 | GPIO3 / I2C1 SCL |

The AHT20 is 3.3V only — do not power it from 5V!

No other hardware is required. The serial console is exposed on the UART pins
(GPIO14/GPIO15, physical pins 8/10) at 115200 baud.

## How it works

```
            ┌──────────────────────────────────────────────────────┐
  HTTP :80  │ BusyBox httpd (nobody:nobody, docroot /srv/wstationd)│
 ─────────► │   /       → cgi-bin/index.cgi   (plain text)         │
            │   /json   → proxy to /cgi-bin/json  (JSON, CORS)     │
            └───────────────────────▲──────────────────────────────┘
                                    │ exported SENSOR_TEMP / SENSOR_RHUM
            ┌───────────────────────┴──────────────────────────────┐
            │ /etc/init.d/S90wstationd                             │
            │   instantiates aht20 @ 0x38 on i2c-1, waits for      │
            │   /sys/bus/i2c/devices/1-0038/hwmon/*                │
            └───────────────────────▲──────────────────────────────┘
                                    │ hwmon sysfs
            ┌───────────────────────┴──────────────────────────────┐
            │ kernel: drivers/hwmon/aht10.c  (temp1_input,         │
            │                                 humidity1_input)     │
            └──────────────────────────────────────────────────────┘
```

The only moving part is `/etc/init.d/S90wstationd`. It instantiates the AHT20 at
I2C address `0x38`, waits for the sensor's `hwmon` attributes to appear, exports
their paths to the environment, and starts BusyBox `httpd` with `/json` mapped
onto the CGI script. `index.cgi` inherits those paths, reads `temp1_input` and
`humidity1_input`, and formats them into °C / °F and relative humidity — plain
text for `/`, JSON for `/json`.

## Repository layout

- `external/configs/wstation_defconfig` — Buildroot board and target configuration.
- `external/board/wstation/` — boot files (`config.txt`, `cmdline.txt`),
    `busybox.config`, `post-build.sh`, and `rootfs_overlay/`.
- `external/board/wstation/rootfs_overlay/` — mirrors the target filesystem.
- `Makefile` — thin wrapper that runs Buildroot with `BR2_EXTERNAL=external`.
- `buildroot/` — the pinned submodule; not this project's code.
- `output/` — generated build tree and images.

## Building

### Host requirements

A Linux build host with the usual Buildroot prerequisites. On Debian/Ubuntu:

```sh
sudo apt install build-essential git make bc bison flex rsync cpio unzip \
                 file wget python3 openssl wpasupplicant libncurses-dev
```

### Clone repo

```sh
git clone --recurse-submodules https://github.com/joshermar/wstation.git
```

### Credentials

Set the three required variables ([below](#required-environment-variables)) in
your environment, or in a `.env` file in the repo root.

### Build

```sh
make
```

The default target initialises the submodule if needed, imports
`external/configs/wstation_defconfig`, and runs Buildroot with `O=$(pwd)/output`
and `BR2_EXTERNAL=$(pwd)/external`. Expect the first build to take a while
(kernel + toolchain download), and later builds to be quick.

Useful targets:

| Target | Purpose |
|---|---|
| `make` | build the image |
| `make menuconfig` | Buildroot configuration |
| `make busybox-menuconfig` | BusyBox applet configuration |
| `make savedefconfig` | write changes back to `external/configs/wstation_defconfig` |
| `make clean` | `rm -rf output/` (keeps `buildroot/` and `.env`) |

### Output

```
output/images/sdcard.img     # boot + rootfs, ready to flash
```

## Required environment variables

These three variables must be set before running `make`; the build aborts if any
is missing or empty. Either export them in your shell, or put them in a `.env`
file in the root of this repository.

| Variable | Purpose |
|---|---|
| `BR_ROOT_PWD` | Root password |
| `BR_WLAN_NET` | WiFi SSID (network name) |
| `BR_WLAN_PSK` | WiFi passphrase, 8–63 characters (hashed at build time) |

```sh
# Example:
BR_ROOT_PWD='youllneverguessme'
BR_WLAN_NET='Tom & Jerry 5GHz'
BR_WLAN_PSK='spikeandtyke'
```

## Flashing and first boot

```sh
sudo dd if=output/images/sdcard.img of=/dev/sdX bs=4M conv=fsync status=progress
```

(or point balenaEtcher / Raspberry Pi Imager at the `.img`).

The hostname is `wstation`, but nothing advertises it: there is no mDNS/Bonjour
responder on the device, and `udhcpc` only sends a hostname option if told to
(`-x hostname:$(hostname)`). Use the DHCP address, or add a static lease / DNS
entry if you want to reach it by name.

## Using the HTTP API

| Route | Content type | Body |
|---|---|---|
| `/` | `text/plain` | `Temp: 21.34°C / 70.41°F` + `Humidity: 45.12%` |
| `/json` | `application/json` | `{"temp": 21.34, "rhum": 45.12}` |

`temp` is °C and `rhum` is relative humidity in percent, both rounded to two
decimals. The JSON route sets `Access-Control-Allow-Origin: *` so it can be
fetched from a browser page served elsewhere. There is no authentication and no
TLS: this is a LAN device!

## Design notes and gotchas

- **The AHT20 is served by the `aht10` driver.** `CONFIG_SENSORS_AHT20` does not
  exist; `drivers/hwmon/aht10.c` binds both `aht10` and `aht20` I2C IDs. In this
  defconfig it is built as a module and loaded on demand via the I2C modalias
  that `new_device` generates. If a future kernel bump makes the sensor
  disappear, check that module first (or pin `CONFIG_SENSORS_AHT10=y` with
  `BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES`).
- **Sensor init is one-shot.** If the sensor doesn't appear within ~10 s of
  boot, `S90wstationd` exits and `httpd` never starts; nothing retries until you
  reboot or run `/etc/init.d/S90wstationd start`. The retry loop exists to
  absorb the module-load race, not hardware faults.
- **Logs go to `/var/log/messages`.** Buildroot installs `S01syslogd` and
  `S02klogd` because BusyBox is configured with `CONFIG_SYSLOGD` / `CONFIG_KLOGD`,
  and the log lives on the ext4 rootfs.
- **`CONFIG_HTTPD` comes from `busybox.config`, not from Buildroot's package
  option.** `BR2_PACKAGE_BUSYBOX_HTTPD` is left unset, and should stay that way:
  enabling it also installs Buildroot's own `S90httpd` init script, and two init
  scripts fighting over port 80 would make `S90wstationd` fail.
- **No package manager, no in-place upgrades.** Anything you change on the
  device is lost on reflash; change the overlay or defconfig and rebuild.
- **The `hwmon` number isn't hardcoded.** The init script discovers it with
  `find`, so it doesn't matter whether the sensor lands on `hwmon0` or a
  different index.
