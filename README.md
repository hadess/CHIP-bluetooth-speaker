Turn a CHIP into a Bluetooth speaker

After flashing your CHIP with Debian, log in as root and launch the
setup script:
```
NAME="My CHIP speaker" DEFAULT_PIN=1234 ./setup.sh
```

Don't forget to change the root and chip user passwords after installation.
The video output will be disabled to avoid interferences and noise coming out
of the speakers with some connectors.

The speaker stops advertising itself while a device is connected, and starts
again as soon as that device disconnects. Page and inquiry scanning compete with
the audio stream for radio time, which causes dropouts on a busy 2.4 GHz band,
so the scanning is kept out of the way while it would do harm. Pairing a new
phone and reconnecting a known one are unaffected.

Find more information about the project this was built for, Blutella, at:
http://www.hadess.net/2016/05/blutella-bluetooth-speaker-receiver.html

FLASHING, NOW THAT NEXT THING CO. IS GONE
-----------------------------------------

`flash.getchip.com` and the NTC apt repository are both dead. The images survive
on the Internet Archive as the [C.H.I.P. Flash Collection](https://archive.org/details/C.h.i.p.FlashCollection):
`stable-server-b149.zip` is the headless Debian 8 image this script is written
for, and the same item has `CHIP-tools.zip` for flashing it over USB FEL.

Debian 8 has also moved to the archive, so `apt-get` has to be repointed before
`setup.sh` will get past its first command. Replace the contents of
`/etc/apt/sources.list` with:

```
deb [trusted=yes] http://archive.debian.org/debian/ jessie main contrib non-free
deb [trusted=yes] http://archive.debian.org/debian-security/ jessie/updates main contrib non-free
```

and put `Acquire::Check-Valid-Until "false";` in `/etc/apt/apt.conf.d/99archive`.
The `[trusted=yes]` is needed because the jessie signing keys have expired; drop
the old `opensource.nextthing.co` line entirely. Note that `apt-get upgrade` has
nothing left to usefully do from here, and is slow on NAND — consider skipping it.

No monitor or keyboard is required for any of this. A CHIP running the server
image comes up as a USB CDC gadget, giving you both a serial console on the
host's `/dev/ttyACM0` and a USB ethernet interface you can ssh over.

GIVING THE BOARD OVER TO PLAYBACK
---------------------------------

Optional, and not run by `setup.sh`. A CHIP has one 1 GHz core and one antenna
shared between WiFi and Bluetooth, so anything else running on it competes with
the audio for both. It is also booting from raw MLC NAND while a stock Debian
install treats that like a disk: rsyslog grows `/var/log` forever, `cron.daily`
rebuilds a man-db index and an mlocate database and backs up dpkg's status every
night, `/tmp` lives on the filesystem, and atime is written on reads. A speaker
needs none of it.

```
sudo ./appliance-trim.sh            # add DISABLE_WIFI=1 to also blacklist 8723bs
```

It disables ModemManager, avahi, ntp, rsyslog, cron, the tty1 getty, pppd-dns
and hwclock-save; mounts the root `noatime`, puts `/tmp` on a tmpfs, and makes
the journal RAM-only with a 16 MB cap. It deliberately leaves `ubihealthd` alone
(see #21 — someone disabled it and later corrupted their flash), and keeps ssh
and the serial consoles on `ttyS0`/`ttyGS0` as recovery paths.

Two consequences worth knowing before you run it:

* **No persistent logs.** `journalctl` shows the current boot only and
  everything is lost on reboot, so capture logs live with `journalctl -f`.
* **The clock starts in 1970 every boot**, since the CHIP has no RTC and ntp is
  disabled. Set it before anything involving TLS or apt.

To undo any single item: `systemctl enable --now <name>` for a service,
`update-rc.d ntp enable` for ntp, `systemctl unmask getty@tty1`, remove the
`noatime` line from `/etc/fstab`, `systemctl disable tmp.mount`, or restore
`/etc/systemd/journald.conf` from the `.bak` the script leaves behind.

SOURCES
-------

The bt-agent.bin binary is a compiled version of [bluez-tools](https://github.com/khvzak/bluez-tools),
which contains many fixes for crashers experienced during the development of
this script.

HARDWARE
--------

For the power supply to the CHIP, I'd recommend either using a powerful
USB charger, or a large high-quality battery coupled with USB power from
another appliance (I connect my speaker to my amp's MP3 player port).
If you don't supply enough or unstable power, you will likely [get
interferences, plops, and similar](https://bbs.nextthing.co/t/basic-guide-to-turning-chip-into-a-bluetooth-audio-receiver-audio-sink/2187/96?u=hadess).

If you're going to use a battery with an intermittent power supply (USB power
is cut when I turn off my amp), you can use [this script](https://github.com/stadar/chip_batt_autoshutdown)
to turn off the CHIP when power is cut.

One failure worth naming, because it looks like a crash and isn't: if the CHIP
powers itself off roughly 40 seconds into boot, with every LED going dark, that
is the AXP209 capping VBUS input at 500 mA because it detected a USB host rather
than a charger — the WiFi/Bluetooth firmware load then pushes it over the limit.
It happens on a computer's port or a powered hub, but not on a plain wall charger
(which shorts the data lines and so is detected as unlimited). Flashing with
CHIP-tools' `-n` flag writes a `bootcmd` that lifts the limit at every boot.

REPORTING PROBLEMS
------------------

Problems can be reported in the usual manner in the project's issues section:
https://github.com/hadess/CHIP-bluetooth-speaker/issues

Note that the script is usually only tested on a single piece of hardware by
the author, but that the script should work on any recent update to the 4.3
and 4.4 kernel releases from NextThingCo.

As a second data point, it was confirmed working in November 2026 on a
pre-production **C.H.I.P. Alpha v0x21 (NTC'15)** with Hynix 8 GB MLC NAND,
flashed with `stable-server-b149` (Debian 8 jessie, kernel 4.4.13-ntc-mlc).
The onboard RTL8723BS Bluetooth is detected and works as an A2DP sink on that
board, so no USB dongle was needed: a phone pairs, audio comes out of the TRRS
jack on both channels, the phone's volume slider drives the hardware mixer, and
it all comes back by itself after a power cycle.

ACKNOWLEDGEMENTS
----------------

The changes in this fork were worked out with Anthropic's Claude Code, using the
Claude Sonnet 5, Claude Fable 5.1 and Claude Opus 5 models, over November and
December 2026. The individual commits carry `Co-Authored-By` trailers naming the
model involved.

Every number quoted in those commit messages was measured on real hardware — a
pre-production C.H.I.P. Alpha v0x21 driving a stereo — rather than reasoned
about. Several plausible-sounding explanations were tested and thrown away along
the way, including WiFi coexistence as the primary cause, PulseAudio's scheduling
priority, NAND housekeeping and the HCI UART. The commit messages say which
measurements support which claim, and where a claim is only a suspicion.

CONTRIBUTING
------------
I'd be happy taking in patches to support other similar Linux-powered boards,
but note that I'm not interested in supporting non-systemd systems. A number
of features that make this installation more resilient require systemd, and
replacing them would be too much work.
