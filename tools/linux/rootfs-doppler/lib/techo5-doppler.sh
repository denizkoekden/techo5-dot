# techo5-doppler.sh: the Echo 1st gen's disks, for its init (initramfs) and boot.sh. Busybox sh.
#
# TECHO5 lives on the SD card, or on the eMMC's main-A partition, the one of Fire OS's two system partitions
# that is not in use. Which of them is for the kernel's command line to say (techo5.disk=main-A), not for what
# is plugged in: a start from the card works on the card. Everything else on the eMMC is only read. Which of
# the two is mmcblk0 depends on the kernel, so each is found by what the card says it is.
BB=${BB:-/bin/busybox.static}

# t5_disk <SD|MMC>: the name of the first disk of that kind, such as mmcblk0.
t5_disk() {
	for d in /sys/block/mmcblk*; do
		[ "$($BB cat "$d/device/type" 2>/dev/null)" = "$1" ] || continue
		case "${d##*/}" in *boot* | *rpmb*) continue ;; esac
		echo "${d##*/}"
		return 0
	done
	return 1
}

# t5_internal: whether this start is from the eMMC.
t5_internal() { $BB grep -q 'techo5\.disk=main-A' /proc/cmdline; }

# t5_part <label>: the name of the eMMC partition with that label, such as mmcblk1p6.
t5_part() {
	_u=$($BB grep -l "^PARTNAME=$1\$" /sys/class/block/"$(t5_disk MMC)"p*/uevent) || return 1
	_u=${_u%/uevent}
	echo "${_u##*/}"
}

# t5_lock_emmc: make the eMMC, its boot areas and every partition read-only in the kernel. Fails if any of
# them stays writable. No eMMC at all is fine: there is nothing to protect. On a start from the eMMC main-A
# stays writable, and so does the disk as a whole, because the kernel refuses writes to every partition of a
# read-only disk. The node of the whole disk goes instead, so nothing can write past the partitions.
t5_lock_emmc() {
	_e=$(t5_disk MMC) || return 0
	_keep=
	if t5_internal; then
		_keep=$(t5_part main-A) || { echo "no main-A partition"; return 1; }
		$BB rm -f "/dev/$_e"
	fi
	for d in /sys/class/block/"$_e"*; do
		case "${d##*/}" in *rpmb*) continue ;; esac
		[ -n "$_keep" ] && case "${d##*/}" in "$_e" | "$_keep") continue ;; esac
		[ -w "$d/force_ro" ] && echo 1 > "$d/force_ro"
		$BB blockdev --setro "/dev/${d##*/}" 2>/dev/null
		[ "$($BB cat "$d/ro")" = 1 ] || { echo "${d##*/} stays writable"; return 1; }
	done
}

# t5_data: the block device of userdata: main-A on a start from the eMMC. Otherwise, waiting for the card, the
# card's second partition, or the file techo5/data.img on its first, for a card that is not to be partitioned.
t5_data() {
	if t5_internal; then
		_p=$(t5_part main-A) && echo "/dev/$_p"
		return
	fi
	_i=0
	until _s=$(t5_disk SD) && [ -b "/dev/${_s}p1" ]; do
		[ $_i -lt 20 ] || return 1
		$BB sleep 1
		_i=$((_i + 1))
	done
	[ -b "/dev/${_s}p2" ] && { echo "/dev/${_s}p2"; return 0; }
	$BB mkdir -p /run/techo5/card
	$BB grep -q ' /run/techo5/card ' /proc/mounts ||
		$BB mount -t vfat -o noatime,umask=077 "/dev/${_s}p1" /run/techo5/card || return 1
	[ -f /run/techo5/card/techo5/data.img ] || return 1
	_l=$($BB losetup -a | $BB sed -n 's/^\([^:]*\):.*data\.img.*/\1/p' | $BB head -n 1)
	if [ -z "$_l" ]; then
		_l=$($BB losetup -f) && $BB losetup "$_l" /run/techo5/card/techo5/data.img || return 1
	fi
	echo "$_l"
}

# t5_idme <mac|btmac>: a factory address, twelve hex digits in lower case, from Fire OS's idme partition. It
# holds several copies, and blank ones are zeros.
t5_idme() {
	_p=$(t5_part idme) || return 1
	$BB strings -n 12 "/dev/$_p" | $BB sed -nE "s/^$1=([0-9A-Fa-f]{12}).*/\1/p" |
		$BB grep -vx 000000000000 | $BB head -n 1 | $BB tr A-F a-f | $BB grep .
}

# t5_board_mac <file> <address>: the address into the Wi-Fi's board data, whose own is Atheros's placeholder,
# the same on every unit. It is six bytes at 8; the two at 4 make the exclusive or of all words 0xffff.
t5_board_mac() {
	_h=$($BB xxd -p -s 4 -l 10 "$1")
	case "$2" in *[!0-9a-f]*) return 1 ;; esac
	[ ${#2} = 12 ] && [ ${#_h} = 20 ] || return 1
	_x=0x${_h%????????????????}
	for _w in $(echo "${_h#????????}$2" | $BB sed 's/..../& /g'); do _x=$((_x ^ 0x$_w)); done
	printf '%04x' $_x | $BB xxd -r -p | $BB dd of="$1" bs=1 seek=4 conv=notrunc 2>/dev/null
	echo "$2" | $BB xxd -r -p | $BB dd of="$1" bs=1 seek=8 conv=notrunc 2>/dev/null
}
