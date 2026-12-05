#!/bin/bash
#
# Optional: give the CHIP over to playing audio, and stop it writing to its NAND
# more than it has to.
#
# A CHIP has one 1 GHz core and one antenna shared between WiFi and Bluetooth.
# Everything else running on it is competing with the audio for both, and on a
# board this small that competition is audible. This removes the things a
# speaker has no use for.
#
# setup.sh does NOT call this. Run it yourself if you want it:
#
#     sudo ./appliance-trim.sh
#
# The CHIP boots from raw MLC NAND, and a stock Debian install treats that like a
# disk: rsyslog grows /var/log forever, cron.daily rebuilds a man-db index and an
# mlocate database and backs up dpkg's status every night, /tmp is on the
# filesystem, and atime is updated on reads. None of that earns its keep on a
# speaker, and all of it costs erase cycles.
#
# Every file edited is backed up next to the original as *.bak. The README
# section "Trimming for flash life" lists how to undo each item individually.
#
# Deliberately NOT touched:
#   * ubihealthd        -- it looks after NAND health. Issue #21 has a report of
#                          someone disabling it and later corrupting their flash.
#   * ssh, and the serial consoles on ttyS0 / ttyGS0
#                       -- these are the recovery paths when networking breaks.
#   * anything this project installs to make the speaker work.
#
set -e

if [[ $EUID -ne 0 ]]; then
   echo "This script must be run as root" 1>&2
   exit 1
fi

# WiFi shares a single antenna with Bluetooth on the CHIP's RTL8723BS, and its
# coexistence arbitration costs audio airtime even when WiFi is idle. Blacklisting
# the driver measurably reduces dropouts -- but if you administer this box over
# WiFi it will cut you off, so it is opt-in.
DISABLE_WIFI=${DISABLE_WIFI:-0}

backup() { [ -f "$1" ] && [ ! -f "$1.bak" ] && cp "$1" "$1.bak" || :; }

echo "== disabling services with no role on a speaker =="
for unit in ModemManager.service avahi-daemon.service avahi-daemon.socket \
            rsyslog.service cron.service pppd-dns.service hwclock-save.service ; do
	systemctl disable "$unit" >/dev/null 2>&1 || :
	systemctl stop "$unit" >/dev/null 2>&1 || :
	echo "   $unit"
done

# ntp ships as a sysv init script, so systemctl disable alone will not stick.
# There is no RTC to keep in sync anyway, and ntpd writes a drift file.
if [ -x /etc/init.d/ntp ] ; then
	systemctl stop ntp >/dev/null 2>&1 || :
	update-rc.d ntp disable >/dev/null 2>&1 || :
	echo "   ntp (sysv)"
fi

# No screen, and setup.sh disables video output, so the tty1 console is useless.
# A template instance has to be masked rather than disabled.
systemctl mask getty@tty1.service >/dev/null 2>&1 || :
systemctl stop getty@tty1.service >/dev/null 2>&1 || :
echo "   getty@tty1.service (serial consoles are kept)"

# setup.sh installs this to stop the heartbeat LED blinking at boot. Our own
# LED handling covers it, and it is the last reason cron existed.
rm -f /etc/cron.d/disable-heartbeat-led

echo "== protecting the flash =="

# atime: every read otherwise writes metadata back to NAND. systemd-remount-fs
# applies fstab options to the already-mounted root at boot.
if ! grep -qE "^[^#]*[[:space:]]/[[:space:]].*noatime" /etc/fstab ; then
	backup /etc/fstab
	printf '# Appliance on raw NAND: no atime writes.\nubi0:rootfs\t/\tubifs\trw,noatime\t0\t0\n' >> /etc/fstab
	mount -o remount,noatime / || :
	echo "   root remounted noatime"
fi

# /tmp on tmpfs. This matters more than it looks: PulseAudio runs with
# PrivateTmp=true, so its runtime directory lives under /tmp and is written to
# constantly. Takes effect at the next boot.
systemctl enable tmp.mount >/dev/null 2>&1 || :
echo "   /tmp will be a tmpfs from the next boot"

# Journal in RAM only, with a bound. With rsyslog disabled, nothing writes logs
# to flash at all -- which also means logs do not survive a reboot.
backup /etc/systemd/journald.conf
cat <<EOF > /etc/systemd/journald.conf
[Journal]
# Appliance on raw NAND: keep the journal in RAM and bound its size.
Storage=volatile
RuntimeMaxUse=16M
ForwardToSyslog=no
ForwardToWall=no
EOF
systemctl restart systemd-journald || :
echo "   journal is volatile, capped at 16M"

# Reclaim what rsyslog already wrote, and stop it being rotated forever.
find /var/log -type f \( -name '*.log' -o -name 'syslog*' -o -name 'messages*' \
     -o -name '*.gz' -o -name '*.[0-9]' \) -delete 2>/dev/null || :
for f in /var/log/wtmp /var/log/btmp /var/log/lastlog ; do [ -f "$f" ] && : > "$f" ; done
echo "   /var/log reclaimed: now $(du -sh /var/log 2>/dev/null | cut -f1)"

if [ "$DISABLE_WIFI" = 1 ] ; then
	cat <<EOF > /etc/modprobe.d/blacklist-8723bs.conf
# WiFi shares one antenna with Bluetooth on the RTL8723BS and its coexistence
# arbitration costs A2DP airtime even with wlan0 down. Delete this file and
# modprobe 8723bs to get WiFi back.
blacklist 8723bs
EOF
	modprobe -r 8723bs 2>/dev/null || :
	echo "   WiFi driver blacklisted (DISABLE_WIFI=1)"
else
	echo "   WiFi left alone (set DISABLE_WIFI=1 to blacklist it)"
fi

cat <<'EOF'

== done ==

Two things to remember about this box now:

  * There are no persistent logs. journalctl shows the current boot only and
    everything is lost on reboot, so capture logs live: journalctl -f
  * The CHIP has no RTC and ntp is now disabled, so the clock starts in 1970
    every boot. Set it before anything involving TLS or apt:
        date -u -s "YYYY-MM-DD HH:MM:SS"

See the README section "Trimming for flash life" to undo any of this.
EOF
