#!/bin/busybox.static sh
# Bring the Echo 1st gen (doppler) up, once, from a rootfs slot. Run by busybox init as its sysinit.
#
# The Dot 3's boot.sh (rootfs-donut) with the Echo 1st gen's board in place of it. Userdata and the store on
# it are on the SD card or on the eMMC's main-A partition (lib/techo5-doppler.sh). The rest of the eMMC is
# only read: before anything else it is made read-only, and the Wi-Fi firmware and the DSP's audio service are
# taken from Fire OS's system partition at every boot, so nothing of Amazon's is copied anywhere.
BB=/bin/busybox.static
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root

STOREDIR=/data/techo5-store
S=/store/techo5

exec > /dev/kmsg 2>&1

$BB mount -o remount,rw / 2>/dev/null
$BB chmod 755 / 2>/dev/null
$BB mount -t proc proc /proc 2>/dev/null
$BB mount -o remount,hidepid=2 /proc 2>/dev/null
# Users other than root run here (avahi, the receivers, and add-ons, each as a user of its own:
# TECHO5's feature/addons), and root writes files of fixed names. The kernel's protections, where it has
# them: links in a folder anyone can write to are followed only when their owner is the follower or the
# folder's, and files and FIFOs there that root does not own are not opened to create. And the kernel
# log, where a driver can print an address or a name, is root's.
for k in protected_symlinks:1 protected_hardlinks:1 protected_fifos:2 protected_regular:2; do
	f=/proc/sys/fs/${k%%:*}
	[ -w "$f" ] && echo "${k##*:}" > "$f" 2>/dev/null
done
[ -w /proc/sys/kernel/dmesg_restrict ] && echo 1 > /proc/sys/kernel/dmesg_restrict
$BB mount -t sysfs sysfs /sys 2>/dev/null
$BB mount -t devtmpfs -o mode=0755 dev /dev 2>/dev/null
# /dev/null has to be the device, first thing on the fresh /dev: everything from here on writes to
# /dev/null, and a redirect into one that isn't there yet makes a plain
# file, root's only, which mdev then leaves alone. A program running as another user (the receivers,
# the DNS helper, an add-on) could then not send its output to /dev/null at all, and whatever read it
# got what others had written.
if [ ! -c /dev/null ]; then
	$BB rm -f /dev/null
	$BB mknod -m 666 /dev/null c 1 3
fi
$BB mkdir -p /dev/pts /dev/shm /tmp /data /android /store
$BB mount -t devpts devpts /dev/pts 2>/dev/null
# POSIX shared memory, where nqptp keeps the clock AirPlay 2's receiver reads (feature/streaming).
# The DSP service's rings are there too, about 3.5 MB of them (techo5-afe).
$BB mount -t tmpfs -o mode=1777,size=8m tmpfs /dev/shm 2>/dev/null
# The initramfs wrote which slot this is into /run before switching; read it before the tmpfs hides it.
SLOT=$($BB cat /run/techo5/slot 2>/dev/null)
# 0755, not the 1777 a tmpfs gets without a mode: root's scripts and the daemon use fixed names in
# /run (the DHCP script, pid files), and the root filesystem runs users other than root (TECHO5's
# feature/addons).
$BB mount -t tmpfs -o mode=0755 tmpfs /run 2>/dev/null
$BB chown 0:0 /run && $BB chmod 755 /run
# /tmp and /var/tmp are memory anyone can write to: bounded, so a user other than root (an add-on) that
# fills them cannot take the memory the daemon needs on a board with 179 MB in all. Nothing of
# TECHO5's own keeps anything there.
$BB mount -t tmpfs -o size=16m,mode=1777 tmpfs /tmp 2>/dev/null
$BB mount -t tmpfs -o mode=0755 tmpfs /var/log 2>/dev/null
$BB mount -t tmpfs -o size=8m,mode=1777 tmpfs /var/tmp 2>/dev/null
[ -s /etc/hostname ] && $BB hostname -F /etc/hostname
$BB mkdir -p /run/techo5
# Root's scratch folder: ntpd's output goes here rather than to a fixed name in /tmp, where a link another
# user left would be written through as root.
$BB chmod 700 /run/techo5
[ -n "$SLOT" ] && echo "$SLOT" > /run/techo5/slot

$BB --install -s 2>/dev/null
for t in slotctl wifi-set techo5-net; do $BB ln -sfn /usr/local/sbin/$t /usr/sbin/$t; done

$BB mdev -s
echo 4 4 1 7 > /proc/sys/kernel/printk
# The serial console's input has no pull-up, in the loader or in the kernel, and a root shell reads it: with
# no adapter on the pads it floats, and noise would be typed there. UART1_RX: input, pulled up, mode 0. And
# no SysRq from a break on that line.
/usr/lib/techo5/doppler/busybox devmem 0x48002182 16 0x118
echo 0 > /proc/sys/kernel/sysrq

say() { echo "techo5-doppler boot: $*"; }
say "slot $($BB cat /run/techo5/slot 2>/dev/null) release $($BB cat /etc/techo5-release 2>/dev/null)"

# --- The eMMC read-only, before anything could write to it. Where that fails nothing of it is used: no
# Wi-Fi firmware and no sound, but the console says why.
. /lib/techo5-doppler.sh
LOCKED=
if why=$(t5_lock_emmc); then LOCKED=1; else say "the eMMC is not locked ($why): no Wi-Fi and no sound"; fi

# A hang ends in a reset: the watchdog is fed every 15 s and bites after 60. Only while this script runs:
# the daemon feeds it from then on (echod's hwdog), so a daemon that freezes resets the board too. Fed
# from here alone, a frozen daemon was kept up for 5 h (14.12.2026).
WDPID=
[ -e /dev/watchdog ] && { $BB watchdog -F -T 60 -t 15 /dev/watchdog & WDPID=$!; }
# An oops leaves the kernel half there: a panic restarts it (panic=10 on the command line).
echo 1 > /proc/sys/kernel/panic_on_oops
# No throttling, as in Amazon's system: the OPPs carry no voltage, so 800 MHz cooled next to nothing and left
# AirPlay short. The critical trip (power-off) is the core's, whatever the governor: at 100 °C rather than
# the device tree's 90. Mainline adds 20 °C to this sensor (constant_pcb), so that is a reading of 80 °C;
# TI names 90 °C (industrial) and 105 °C (extended) junction for the DM3730.
for z in /sys/class/thermal/thermal_zone*; do
	[ -w $z/policy ] && echo user_space > $z/policy
	for t in $z/trip_point_*_type; do
		[ "$(cat $t)" = critical ] && echo 100000 > ${t%_type}_temp
	done
done

# --- Userdata first: the store is on it.
DATA=$(t5_data)
# commit=60: ext4 commits its journal every 60 s rather than every 5 s. eMMC wears with what is written
# to it, and each commit writes journal blocks however little changed (TECHO5's techo5-lib.sh,
# t5_data_commit, measured on a Show 8). What syncs itself is unaffected: the daemon's state and alive
# marker fsync as they are written, and its log is flushed after every warning or error. A power cut can
# lose up to 60 s of writes nothing synced, such as routine log lines. No lazytime: the Dot 2's 3.18
# kernel does not know it. A userdata already mounted without it is remounted with it, and a mount
# that refuses it is made again with the options it had before.
[ -r /lib/techo5-fsck.sh ] && . /lib/techo5-fsck.sh && t5_fsck_dev "$DATA"
{ $BB mount -t ext4 -o noatime,commit=60 $DATA /data 2>/dev/null ||
	$BB mount -t ext4 -o noatime $DATA /data 2>/dev/null; } && $BB mkdir -p /data/techo5-linux
[ -L /data/techo5-linux/fsck-next-boot ] && $BB rm -f /data/techo5-linux/fsck-next-boot
if [ -f /data/techo5-linux/fsck-next-boot ] && command -v e2fsck >/dev/null 2>&1; then
	$BB sync
	if $BB umount /data 2>/dev/null; then
		t5_fsck_dev "$DATA" force
		{ $BB mount -t ext4 -o noatime,commit=60 $DATA /data 2>/dev/null ||
			$BB mount -t ext4 -o noatime $DATA /data 2>/dev/null; } &&
			$BB mkdir -p /data/techo5-linux && $BB rm -f /data/techo5-linux/fsck-next-boot 2>/dev/null
	fi
fi
[ -d /data/techo5-linux ] && command -v t5_fsck_flush_log >/dev/null 2>&1 && t5_fsck_flush_log /data/techo5-linux
$BB grep -q ' /data ext4 .*commit=60' /proc/mounts || $BB mount -o remount,noatime,commit=60 /data 2>/dev/null
say "userdata $([ -d /data/techo5-linux ] && echo mounted || echo unavailable)"
[ ! -L /data/techo5-linux ] && $BB chmod 700 /data/techo5-linux 2>/dev/null
# And the logs in it are root's alone too, whatever made them before; links left there go.
for p in /data/techo5-linux/*.log*; do
	[ -L "$p" ] && $BB rm -f "$p"
	[ -e "$p" ] && [ ! -L "$p" ] && $BB chmod 600 "$p" 2>/dev/null
done
# The installer makes the store from TWRP, where all of it came out writable by every user (#75):
# on the Dot 3 and the Input it sits on userdata (/data is 0771), so only root may enter or write it.
[ ! -L $STOREDIR ] && $BB chmod 700 $STOREDIR 2>/dev/null
$BB mount --bind $STOREDIR /store 2>/dev/null
lock_store() {
	local p
	for p in $S/slots/*.state; do
		[ -L "$p" ] && $BB rm -f "$p"
	done
	[ ! -L /store ] && $BB chmod go-w /store 2>/dev/null
	[ ! -L $S ] && $BB chmod 700 $S 2>/dev/null
	for p in /store $S $S/slots $S/slots/a $S/slots/b $S/firmware $S/firmware/* \
		$S/modules $S/modules/* $S/audio-algorithms $S/audio-algorithms/* \
		$S/linux.img $S/linux-prev.img $S/twrp.img $S/back-to-linux.sh \
		$S/.techo5-store $S/active $S/slots/*.state; do
		[ -e "$p" ] && [ ! -L "$p" ] && $BB chmod go-w "$p" 2>/dev/null
	done
}
lock_store
say "store $([ -e $S/.techo5-store ] && echo mounted || echo unavailable)"
[ -d /data/techo5-linux ] && $BB mkdir -p /data/misc/echolocal
[ -d /data/misc/echolocal ] && [ ! -L /data/misc/echolocal ] && $BB chmod 700 /data/misc/echolocal
if [ -d /data/misc/echolocal ] && { [ ! -e /data/misc/echolocal/timezone ] || [ ! -e /data/misc/echolocal/localtime ]; }; then
	$BB ln -sfn /usr/share/zoneinfo/UTC /data/misc/echolocal/localtime
	$BB rm -f /data/misc/echolocal/timezone /data/misc/echolocal/timezone-set-here
	echo UTC > /data/misc/echolocal/timezone
fi
# Why this boot happened, for Last boot reason (echod's diagnostics), as on TECHO5's images: a restart
# on purpose leaves its reason in restart-reason (shutdown.sh for any reboot through init, the daemon
# for its own, and the trial's reboot below); a kernel that panicked leaves a dmesg record in pstore. This
# board's loader says nothing about the rest.
t5_boot_reason() {
	r=$($BB cat /data/techo5-linux/restart-reason 2>/dev/null)
	$BB rm -f /data/techo5-linux/restart-reason
	case "$r" in update | restart | recovery)
		echo "$r"
		return
		;;
	esac
	if $BB ls /sys/fs/pstore/dmesg-* >/dev/null 2>&1; then
		echo panic
		return
	fi
	echo unknown
}
$BB mount -t pstore pstore /sys/fs/pstore 2>/dev/null
t5_boot_reason > /run/techo5/boot-reason
if [ -d /data/techo5-linux ] && { $BB mount -t pstore pstore /sys/fs/pstore 2>/dev/null || [ -d /sys/fs/pstore ]; }; then
	for f in /sys/fs/pstore/*; do
		[ -e "$f" ] || continue
		$BB mkdir -p /data/techo5-linux/crash
		$BB cp "$f" "/data/techo5-linux/crash/$($BB date +%Y%m%d-%H%M%S)-${f##*/}" 2>/dev/null &&
			say "kernel crash record kept: ${f##*/}" && $BB rm -f "$f"
	done
fi
if [ -d /usr/share/techo5/models ] && [ -d /data/misc/echolocal ]; then
	$BB mkdir -p /data/misc/echolocal/models
	n=0
	for f in /usr/share/techo5/models/*; do
		[ -e "/data/misc/echolocal/models/${f##*/}" ] && continue
		wbase=${f##*/}; [ -e "/data/misc/echolocal/models/${wbase%.*}.removed" ] && continue
		$BB cp "$f" /data/misc/echolocal/models/ && n=$((n + 1))
	done
	[ $n -gt 0 ] && say "wake word models: $n files added from the image"
fi

# --- The loopback, which nothing else brings up: AirPlay 2's receiver and nqptp talk over it (localhost:9000).
# Without it the daemon keeps the classic AirPlay receiver (feature/streaming).
$BB ip link set lo up 2>/dev/null

# --- Inbound closed except what the Dot serves, before any network exists.
/usr/local/sbin/techo5-firewall 2>&1 | while read -r l; do say "$l"; done

# --- Wi-Fi: mainline's ath6kl, with the firmware and calibration of the unit's own Fire OS, copied into RAM
# from its system partition. They are Amazon's, so never in a published rootfs.
MODS=/usr/lib/techo5/modules
F=ath6k/AR6004/hw3.0
SYSTEM=
if [ -n "$LOCKED" ] && E=$(t5_disk MMC); then
	$BB mkdir -p /android /run/firmware/$F
	# Fire OS is on main-A or main-B, and the other may be empty, or TECHO5's own.
	for n in $($BB grep -lE '^PARTNAME=main-[AB]$' /sys/class/block/${E}p*/uevent); do
		n=${n%/uevent}
		n=/dev/${n##*/}
		$BB mount -t ext4 -o ro,noload $n /android 2>/dev/null || continue
		if [ -s /android/lib/firmware/$F/fw.ram.bin ]; then
			SYSTEM=$n
			for f in fw.ram.bin otp.bin bdata.bin; do $BB cp /android/lib/firmware/$F/$f /run/firmware/$F/; done
			m=$(t5_idme mac) && t5_board_mac /run/firmware/$F/bdata.bin "$m" || say "no factory Wi-Fi address"
		fi
		$BB umount /android
		[ -n "$SYSTEM" ] && break
	done
fi
if [ -n "$SYSTEM" ]; then
	# techo5-afe waits for this.
	echo "$SYSTEM" > /run/techo5/stock
	echo -n /run/firmware > /sys/module/firmware_class/parameters/path
	# board_mac: the address just written, not the placeholder in the chip's own memory.
	$BB insmod $MODS/ath6kl_core.ko board_mac=1 && $BB insmod $MODS/ath6kl_sdio.ko
	i=0
	while [ $i -lt 30 ] && [ ! -e /sys/class/net/wlan0 ]; do $BB sleep 1; i=$((i + 1)); done
	say "wlan0 $([ -e /sys/class/net/wlan0 ] && echo up || echo missing) after ${i}s"
else
	say "no Fire OS system partition: no Wi-Fi and no sound"
fi

# --- The network: the one set with wifi-set, or the one Fire OS saved (usr/local/sbin/techo5-net).
# With neither, a configuration with no network in it: the supplicant then runs all the same, which the
# daemon needs to offer its setup hotspot and Improv.
NETS=/data/techo5-linux/wpa_supplicant.conf
[ -d /data/techo5-linux ] && [ ! -s $NETS ] && [ ! -s /data/techo5-linux/wifi.conf ] &&
	( umask 077; printf 'ctrl_interface=/run/wpa\nupdate_config=0\n' > $NETS )
IP=$(/usr/local/sbin/techo5-net)
say "address ${IP:-none}"

# --- SSH belongs to the daemon (feature/security); here it only gets its places on userdata.
KEYS=/data/misc/echolocal/ssh
HOSTKEYS=/data/techo5-linux/dropbear
if [ -d /data/techo5-linux ]; then
	$BB mkdir -p $KEYS $HOSTKEYS
	for p in $KEYS $HOSTKEYS; do
		[ ! -L "$p" ] && $BB chmod 700 "$p"
	done
	[ -L /root/.ssh ] || $BB rm -rf /root/.ssh
	$BB ln -sfn $KEYS /root/.ssh
	[ -L /etc/dropbear ] || $BB rm -rf /etc/dropbear
	$BB ln -sfn $HOSTKEYS /etc/dropbear
fi

# The clock starts in 1970: several time servers, the home's own first, in the background (as on the
# Dot 2, techo5#77), then ntpd keeps running.
gw=$($BB route -n 2>/dev/null | $BB awk '$1 == "0.0.0.0" { print $2; exit }')
own=$($BB head -n 1 /data/misc/echolocal/ntp-server 2>/dev/null | $BB tr -cd 'A-Za-z0-9.:-')
( n=0
	until $BB timeout -s KILL 40 $BB ntpd -n -q ${own:+-p "$own"} -p time.cloudflare.com -p time.google.com -p 0.pool.ntp.org -p 1.pool.ntp.org ${gw:+-p "$gw"} > /run/techo5/ntpd.log 2>&1; do
		n=$((n + 1))
		[ $n -ge 30 ] && { echo "techo5-doppler boot: clock not set yet, no time server answered; ntpd keeps trying" > /dev/kmsg; break; }
		$BB sleep 60
	done
	if [ $n -lt 30 ]; then
		$BB hwclock -w -u 2>/dev/null
		: > /run/techo5/ntp-set
		echo "techo5-doppler boot: clock $($BB date)" > /dev/kmsg
	fi
	exec $BB ntpd -n -S /etc/techo5/ntp-event.sh ${own:+-p "$own"} -p time.cloudflare.com -p time.google.com -p 0.pool.ntp.org -p 1.pool.ntp.org ${gw:+-p "$gw"} > /dev/null 2>&1 ) &

# --- The services' own users (as on the Dot 2).
$BB grep -q '^messagebus:' /etc/group || echo 'messagebus:x:101:messagebus' >> /etc/group
$BB grep -q '^messagebus:' /etc/passwd || echo 'messagebus:x:100:101:messagebus:/run/dbus:/sbin/nologin' >> /etc/passwd
$BB grep -q '^bluealsa:' /etc/passwd || echo 'bluealsa:x:120:18:bluealsa:/var/lib/bluealsa:/sbin/nologin' >> /etc/passwd
$BB grep -q '^avahi:' /etc/group || echo 'avahi:x:86:' >> /etc/group
$BB grep -q '^avahi:' /etc/passwd || echo 'avahi:x:86:86:avahi:/var/lib/avahi:/sbin/nologin' >> /etc/passwd
$BB grep -q '^streaming:' /etc/group || echo 'streaming:x:88:' >> /etc/group
$BB grep -q '^streaming:' /etc/passwd || echo 'streaming:x:88:88:streaming:/var/empty:/sbin/nologin' >> /etc/passwd
$BB grep -q '^inet:' /etc/group || echo 'inet:x:3003:' >> /etc/group
for u in avahi streaming; do
	$BB grep -Eq "^inet:.*[:,]$u(,|\$)" /etc/group || $BB sed -i -E "/^inet:/{s/:\$/:$u/;t;s/\$/,$u/}" /etc/group
done
# The sign-in hotspot's DHCP and DNS (TECHO5's echod feature/portal): dnsmasq drops root for a user of its
# own once its sockets are open, owning nothing but the hotspot's leases, in inet (3003) for the sockets it
# opens to the name servers after, as on the Shows (uid and gid 90). Not made where 90 is somebody else's:
# with no techo5-dns the daemon offers no hotspot rather than run dnsmasq as root.
if [ -x /usr/sbin/dnsmasq ] && ! $BB grep -q '^techo5-dns:' /etc/passwd; then
	if $BB cut -d: -f3 /etc/passwd | $BB grep -qx 90 ||
		$BB grep -v '^techo5-dns:' /etc/group | $BB cut -d: -f3 | $BB grep -qx 90; then
		echo "techo5-doppler boot: uid or gid 90 is taken; no techo5-dns, so no sign-in hotspot" > /dev/kmsg
	else
		$BB grep -q '^techo5-dns:' /etc/group || echo 'techo5-dns:x:90:' >> /etc/group
		echo 'techo5-dns:x:90:90:techo5-dns:/var/empty:/sbin/nologin' >> /etc/passwd
	fi
fi
if $BB grep -q '^techo5-dns:' /etc/passwd; then
	$BB grep -Eq "^inet:.*[:,]techo5-dns(,|\$)" /etc/group || $BB sed -i -E "/^inet:/{s/:\$/:techo5-dns/;t;s/\$/,techo5-dns/}" /etc/group
fi

# --- Bluetooth: the chip by techo5-bt-attach, with the factory address, and BlueZ, bluez-alsa and echod's BLE
# proxy on hci0 as on the Dot 2 (usr/local/sbin/techo5-bt). Connections go through bluetoothd (-E).
if [ -d /data/techo5-linux ]; then
	b=/data/techo5-linux/bluetooth
	$BB mkdir -p $b
	[ -n "$LOCKED" ] && [ ! -s $b/bdaddr ] && a=$(t5_idme btmac) && echo "$a" > $b/bdaddr
	TECHO5_BT_CONNECT=1 /usr/local/sbin/techo5-bt > /dev/null 2>&1 &
fi

# --- Everything the daemon needs is there: let it start (techo5-run waits on this). The watchdog goes to
# the daemon: busybox stops it on TERM (magic close), and the daemon opens it as it starts.
[ -n "$WDPID" ] && kill "$WDPID"
$BB touch /run/techo5/ready
say "ready at $($BB date)"

# The way in when the daemon, whose SSH it is, will not run: the same server with the same keys, where SSH is
# switched on (config.Security).
ssh_without_daemon() {
	[ -s $KEYS/authorized_keys ] && $BB grep -q '"ssh": *true' /data/misc/echolocal/state.json 2>/dev/null &&
		! $BB pidof dropbear > /dev/null && dropbear -R -s -p 22 -P /run/dropbear.pid &&
		echo "techo5-doppler boot: SSH started without the daemon" > /dev/kmsg
}

# A boot is healthy once the daemon has stayed up for a while (as on the Dot 2) and the Wi-Fi is there: then
# the slot is committed. Without the second, a slot whose radio does not come up would be kept, and nobody
# could reach it to put it right. Being on a network is not asked for: a new unit has none.
(
	$BB sleep 60
	healthy=
	n=0
	while [ $n -lt 5 ]; do
		p1=$($BB pidof echod)
		$BB sleep 30
		p2=$($BB pidof echod)
		if [ -n "$p1" ] && [ "$p1" = "$p2" ] && [ -e /sys/class/net/wlan0 ]; then healthy=1; break; fi
		n=$((n + 1))
	done
	if [ -n "$healthy" ]; then
		/usr/local/sbin/slotctl commit > /dev/kmsg 2>&1
		echo "techo5-doppler boot: healthy; slot committed" > /dev/kmsg
	else
		case "$($BB cat $S/slots/$SLOT.state 2>/dev/null)" in
		trial*)
			echo "techo5-doppler boot: slot $SLOT on trial never became healthy; rebooting to spend a try" > /dev/kmsg
			echo recovery > /data/techo5-linux/restart-reason 2>/dev/null
			$BB sync
			$BB reboot
			;;
		*)
			echo "techo5-doppler boot: the daemon is not staying up, or there is no Wi-Fi" > /dev/kmsg
			ssh_without_daemon
			;;
		esac
	fi
) &

# Anything of the owner's, as on TECHO5's images, kept on userdata because the root filesystem is
# replaced by an update: a helper that has to be running all the time, a mount, a tunnel. Executable,
# or it is not started, and in the background with its output captured, so a script that fails cannot
# hold up the daemon or hide why. Last, after the daemon has been let start and the health check is
# under way, so neither waits on it. One previous boot's output is kept, so a helper that chatters
# cannot grow the file forever; and appended to, like every log here, so techo5-logs can empty it in
# place during a long boot.
if [ -x /data/techo5-linux/rc.local ]; then
	$BB mv -f /data/techo5-linux/rc.local.log /data/techo5-linux/rc.local.log.1 2>/dev/null
	(/data/techo5-linux/rc.local >> /data/techo5-linux/rc.local.log 2>&1) &
	say "rc.local started"
fi
