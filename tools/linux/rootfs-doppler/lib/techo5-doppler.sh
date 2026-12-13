# techo5-doppler.sh: the Echo 1st gen's disks, for its init (initramfs) and boot.sh. Busybox sh.
#
# The eMMC keeps Fire OS untouched: TECHO5 lives on the SD card and only reads from the eMMC. Which of the
# two is mmcblk0 depends on the kernel, so each is found by what the card says it is.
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

# t5_lock_emmc: make the eMMC, its boot areas and every partition read-only in the kernel. Fails if any of
# them stays writable. No eMMC at all is fine: there is nothing to protect.
t5_lock_emmc() {
	_e=$(t5_disk MMC) || return 0
	for d in /sys/class/block/"$_e"*; do
		case "${d##*/}" in *rpmb*) continue ;; esac
		[ -w "$d/force_ro" ] && echo 1 > "$d/force_ro"
		$BB blockdev --setro "/dev/${d##*/}" 2>/dev/null
		[ "$($BB cat "$d/ro")" = 1 ] || { echo "${d##*/} stays writable"; return 1; }
	done
}

# t5_data: the block device of userdata, waiting for the card. The card's second partition, or the file
# techo5/data.img on its first, for a card that is not to be partitioned.
t5_data() {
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
