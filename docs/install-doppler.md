# Installing on the Echo 1st gen (doppler)

> **In development.** The installer below has run in QEMU, against a copy of one unit's eMMC, and not on a second
> Echo. The unit it was written on was set up by hand, the same way. What it writes is listed under
> [What it changes](#what-it-changes).

The Echo 1st gen has no USB and no fastboot. Its ROM starts from an SD card, though, if one is wired to the pads
under the rubber foot. So this takes a soldering iron once; afterwards the unit starts from its own eMMC, and the
wires can go.

There is no download for it yet: the U-Boot, the kernel and the DSP's modules come from
[echo1-linux](https://github.com/denizkoekden/echo1-linux), the root filesystem from this repository.

## What you need

- An Echo 1st gen (SK705DI) with Fire OS on `main-B`, which is what the installer checks for. Units that took an update the other way
  round have it on `main-A`, and the installer stops there.
- An SD card slot and a 3.3 V serial adapter, wired as [echoroot](https://gitlab.com/AndreRH/echoroot) and
  [echoroot2026](https://github.com/pzbitskiy/echoroot2026) show. The card runs on one data line.
- A card with an MBR and one FAT32 partition, with 1 GB free for the backup.
- A first stage loader (`MLO`) that starts from the card: the echoroot pages say where to get it. It isn't part of this
  project.

## The card

```
MLO
u-boot.bin                          echo1-linux, misto_sd1bit
techo5/uimage                       the kernel and device tree for a start from the card
techo5/initrd
techo5/install/uImage               the U-Boot for main-A, misto_int1bit, wrapped as a kernel
techo5/install/kernel               the kernel and device tree with techo5.disk=main-A
techo5/install/initrd
techo5/install/rootfs.tar.gz        build-dot-rootfs.py --board doppler
techo5/install/SHA256SUMS           of the four files above, in sha256sum's format
```

`tools/doppler-karte.sh` in echo1-linux puts all of it but `MLO` together.

## Installing

1. Put the card in, connect the serial adapter (115200 baud, 8N1) and plug the Echo in. With no TECHO5 on the card,
   it stays in the ramdisk with a root shell on the serial console.
2. `techo5-install check` says what it finds, and stops with the reason if something doesn't fit.
3. `techo5-install backup` copies the whole eMMC to the card, then reads it back and compares. It takes about half an
   hour. Copy `techo5-backup` from the card to your computer as well, and keep it to yourself: it holds the unit's
   addresses, its serial number and Amazon's software.
4. `techo5-install install` asks once, copies TECHO5 to `main-A`, reads it back, and then moves the start marker.
5. Unplug the Echo, take the card out, and plug it in again. With no Wi-Fi set up, it opens its setup hotspot: see
   TECHO5's [setup guide](https://github.com/HuskerMinion/techo5/blob/main/docs/setup.md).

Going back to Fire OS: start from the card again and run `techo5-install undo`.

## What it changes

- `main-A`, the Fire OS system partition that isn't in use. The installer goes on only when it is empty or holds an earlier TECHO5, and it keeps the
  file system that is there.
- One sector in the `idme` partition, with the file `boot.idme`: which system partition Amazon's U-Boot starts from. Where
  the file lies differs from unit to unit. The installer finds it by changing the file in a copy of the partition
  in RAM and looking which sector differs. The sector is written last, and the old one is kept on the card
  (`techo5-backup/start-marker-fireos.bin`) and on `main-A`.

Everything else stays read-only in the kernel while it works. Until the marker is written, the unit starts Fire OS as
before. The card always wins over the eMMC, so a unit that no longer starts by itself can still be started from it.

## Before you take the wires off

Without the serial console and the card, Wi-Fi is the only way in. So, with the wires still on:

1. Set up Wi-Fi and Home Assistant, send your public SSH key with the `esphome.<device>_ssh_keys` action, and turn
   the **SSH** switch on.
2. Log in over SSH once, and install an image over Wi-Fi once: copy the `rootfs.tar.gz` to `/data/techo5-linux`, then
   `slotctl install <file>` and `reboot`. A slot that doesn't come up twice is given up, and the unit goes back to the one before.
3. Take the wires off the serial adapter (one without power can hold the line low), take the card out, then cut the power and plug the Echo in a few times. It has to be back on Wi-Fi each
   time.

What can't be repaired over Wi-Fi: `/data/boot`, with the second U-Boot, the kernel and the ramdisk, exists only once.
Leave it alone unless the card slot is wired.
