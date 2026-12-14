# Echo 1st gen (2014) — `doppler`

> **In development, on one unit.** It starts from an SD card, or from its own eMMC, into a TECHO5 image and
> answers as a Home Assistant voice satellite. There is no installer, and the image needs parts that aren't
> in this repository ([The image](#the-image)). [The first unit](#the-first-unit) has what was measured and
> what is open.

The Echo 1st gen shares nothing with the MediaTek Echos. It is an OMAP3: one Cortex-A8 core, 256 MB of
RAM, and a DSP that the microphones and the speaker hang off. TECHO5 runs on it with a mainline kernel
and with a daemon build of its own (`-tags dot,doppler`).

## Identity

| Item | Value |
|---|---|
| Model (on the label) | SK705DI (2014) |
| Board name in Amazon's firmware | `doppler`, also `misto` |
| Mainline device tree | `omap3-echo.dts` (André Hentschel), in Linux since 5.6 |

## Board

| Item | Value |
|---|---|
| SoC | TI DM3725, one Cortex-A8 at 1 GHz and a C64x+ DSP at 800 MHz, the clocks Amazon's kernel runs them at ([Clocks](#clocks)), a GP part: its ROM runs unsigned loaders from an SD card |
| Memory | 256 MB LPDDR, of which the mainline kernel has 179 MB: the rest is the DSP's |
| Storage | 4 GB eMMC |
| Microphones | 7, read by the DSP |
| Speaker | TI `TLV320AIC32x4` on i2c, fed by the DSP |
| Ring | 12 RGB LEDs on four TI LP5523, in the kernel as multicolor LEDs `q1:channel0` to `q4:channel2` |
| Buttons | action (`gpio-keys`, 138), mute, and the volume ring, a rotary encoder (`REL_X`) |
| Mute | a hardware latch. The kernel reports its state as `KEY_MUTE`; software switches it over outputs of two of the LP5523 |
| Wi-Fi / Bluetooth | Qualcomm QCA6234: `ath6kl` on SDIO (AR6004 hw3.0), with the firmware and calibration data of the unit's own Fire OS. Both radios get their factory addresses from the `idme` partition ([Wi-Fi and Bluetooth](#wi-fi-and-bluetooth)) |

## The DSP

The converters are wired to the DSP, so there is no sound card to open for the microphones. Amazon's
audio service and its DSP program, run unchanged from the unit's own system partition (mounted read
only), do the capture: the seven microphones come out mixed to one 16 kHz mono signal, in a ring in
shared memory. Playback goes the other way, 48 kHz stereo into the service's queue. Both are
Amazon's, so an image can't carry them and has to take them from the unit it is built for.

The kernel side is TI's DSPLink (GPL) ported to the current kernel. What the daemon needs from the image:

- `/dev/shm/BMicsOut.shm`, the service's microphone ring, which the daemon only reads;
- `/run/techo5/speaker`, a FIFO with a reader on it that hands the sound to the service's queue. The queue
  is cut to 96 ms, from the half a second Amazon's system keeps, so that a wake word isn't answered late.

At the 520 MHz the first stage loader leaves it at, the DSP drops microphone frames whenever the speaker
plays. `techo5-afe` sets it to Amazon's 800 MHz.

Amazon's service must not be killed while the DSP runs. With its link closed, the DSP's next access to
memory is a bus error, and that can panic the kernel. Shutdown therefore leaves it alone: the speaker's DAC
fades out, the filesystems go read-only, and the unit resets. Asked to stop (`TERM`), the service ended and
came back 8 times out of 8, in about ten seconds.

## Sound and volume

The amplifier is always on: its enable line (gpio 129) switches, but mutes nothing on this board. Every change of the
DAC's output stage is therefore heard, and the rule is to leave it alone. Before a restart `codec still` mutes the DAC
and stops its digital side only; the output stage keeps its level through the reset. `codec an` finds it up and the
restart is silent (one run, with a microphone next to the unit). Ramping the output down before the reset and up again
after it popped each time, however slowly. The kernel's own driver for the DAC popped as well, and the device tree now
leaves it out.

After a power cut the output has to come up once. `codec an` turns the output stage on before the DAC's reference, and
the output follows the reference up slowly, with a soft thump. The other way round it jumps, with a loud pop.

The DAC also needs its reset line (gpio 74) pulsed after a power cut, which the kernel's driver did. Without it the DAC's
filter memory holds random values: the registers read as their defaults, the filters don't, and the first cold start without
the driver played noise at full level. Restarts never showed it, because the DAC keeps its memory through them.
`codec an` therefore compares the DAC with what it loads, resets it if anything differs, and leaves it off if the filters
still don't match. The filter memory can only be read while the DAC is powered down, and the DAC only reports that with its
analog side up; read too early, it looked wrong after each restart and caused a reset that popped. The DAC stays muted
until the DSP runs and the volume is set; `codec laut` then fades it in and mutes it again if its filters overflow.

Playback goes through the parts Fire OS uses. The DSP sums the two channels to mono. The DAC is the crossover: the left
channel drives the woofer and the right one the tweeter, split at 1 kHz with a high-pass at about 40 Hz, and a
limiter at -6 dBFS. `techo5-afe` loads it with the coefficients from Amazon's kernel. I read them from the disassembly and
haven't compared them with the registers of a running Fire OS.

The volume is Fire OS's own too. Its table turns a percentage into 0 to 175 in half-dB steps, 127 being 0 dB and 175
+24 dB, and its audio service gives that to the DAC and to the DSP. The daemon calls the service on Fire OS's own
D-Bus (`setrawVolumeInt`), in steps of 3 dB every 20 ms, and leaves the last value in `/run/techo5/volume.last` for
`techo5-afe`. It scales only what has to be quieter than the rest, such as a reply under music. 30%
gives 99, 50% gives 125.

Measured with the unit's microphones:

- The DSP is flat from 85 to 145 at levels from -51 to -12 dBFS: the response stays within a few tenths of a dB.
- At 160 it lifts the sound by about 0.5 dB, and at 175 by 2 to 2.4 dB from 150 Hz up.
- Loud bass is held back by up to 6 dB at 160, with the treble almost unchanged.

The DSP's echo canceller takes 18 to 25 dB out of steady noise the unit plays at 50%, over four bands from 200 Hz to 4 kHz and
against noise from another speaker, which it lets through. At 30% the same sum gives 3 to 15 dB, where the room's own noise
sets the limit. One run each. With music at 50%, both of two spoken questions got their answer, and over pink noise at 30%
three of three.

Turning the ring while a phone plays used to drain the 96 ms in front of the DSP to 4 ms, which crackled. `shmq_tool` now has
the same real-time priority as the daemon's write loop. Of about 650 readings
in a run of 96 steps, 8 to 70 were under 10 ms before, and one at most in the five runs since.

The one core is tight while a track starts: Music Assistant sends half a minute ahead, and that has to be decrypted and
decoded. So the daemon's write loop has a thread of its own with real-time priority, and FLAC is decoded only four seconds
ahead. Before that, the first five to eight seconds of every track had about 100 skips in them. A steady 500 Hz tone, recorded
with the unit's own microphones for four seconds, now has no gap.

## Clocks

Read from the PLL registers with Amazon's kernel running: 1000 MHz for the CPU and 800 MHz for the DSP, with
VDD1 at 1.35 V and the chip's speed bin fused for it. The image runs the same. VDD1 stays at 1.35 V at every
clock, as both cores hang off it.

The kernel reads 78 to 80 °C at the die in normal use and 84 to 86 °C after 7 minutes of full CPU load or 90 seconds of AirPlay. The kernel lowers the CPU's clock from 85 °C on (800, then 600 MHz) and shuts down at 90 °C. In the
load test it held the temperature there, and nothing shut down. It does step in: in the first 20 minutes after a start the
CPU spent a third of the time at 800 MHz, and during AirPlay it stayed at 600 and 800.

## Wi-Fi and Bluetooth

The calibration data in Fire OS and the radio's own memory both carry a placeholder address, the same on
every unit. The unit's own are in the eMMC's `idme` partition. At each boot `boot.sh` writes the Wi-Fi one into the copy of
the calibration data it loads, and a module parameter (`board_mac`) has the chip take that in place of its
own, as Amazon's driver does. `techo5-bt-attach` sets the Bluetooth one.

The radio uses 802.11n, although `ath6kl` doesn't list it for this chip: the driver's statistics show rates up to
270 Mbit/s. Under load they drop to 27 Mbit/s most of the time, with Bluetooth scanning or not, and a download gets about
20 Mbit/s. Why isn't known.

Bluetooth is an AR3002 on UART3, attached with `hciattach` (`ath3k`). With the configuration in Fire OS it has
no low energy. linux-firmware's `ar3k/1020201` files give it Bluetooth 4.0 with low energy.

Wi-Fi setup is a hotspot of the unit's own, or Improv over Bluetooth. With no network, the unit offers both 45
seconds after the daemon starts. A phone that joins "Setup" and the unit's name gets a page with the networks
around, and a press of the action button allows the one it sends. Holding the mute button to start a setup, as on
the Dots, doesn't work here: the kernel only sees the state of the latch.

This firmware offers the driver one interface (`iw` gets "Not a supported interface type" for a second), so the
hotspot takes the place of the link, and there is no sign-in hotspot, which needs both. The access point needs two
changes to `ath6kl`:

- hostapd deauthenticates everyone when it starts. The driver hands that broadcast to the chip, which then takes its
  own access point down without saying so: everything looks started, and nothing is sent. The stations are now
  deauthenticated one by one.
- On an open network hostapd clears a new station's "authorized" flag and doesn't set it again. The chip then
  drops every frame addressed to that station: a phone gets its address, which is broadcast, and no page.
  On an open network a station is now always authorized.

I've set up one unit this way, with one phone.

## Memory

With Amazon's own first stage loader, RAM loses bits once the mainline kernel lets it refresh itself
in idle: the clock enable pin is never connected, and only a quarter of the RAM is told to refresh. A unit
crashed after five minutes of idling until both were set right from U-Boot:

```
mw.w 0x48002262 0x18; mw.l 0x6d00008c 0x20
```

With them, it idled for 30 minutes on two kernels.

## Boot

### From an SD card

Wired to the pads under the rubber foot
([echoroot](https://gitlab.com/AndreRH/echoroot) and
[echoroot2026](https://github.com/pzbitskiy/echoroot2026) describe them). The ROM tries the card first, so the card always wins and stays the way back in.

The U-Boot on the card sets the two registers above, then loads `techo5/uimage` (kernel and device tree)
and `techo5/initrd` and starts them, with nobody at the serial console. It takes 41 seconds from reset to
the daemon. Two things it needs:

- It refuses writes to the eMMC. Amazon's U-Boot keeps status values there, and rewrites them at every start.
- It hands the watchdog over with 60 seconds on it. The kernel says nothing and feeds nothing for its first
  12 seconds, and U-Boot's own 10 would reset it in a loop. The watchdog's registers are slow, so each write
  has to be waited for, or the last one is lost.

### From the eMMC

Fire OS has two system partitions and runs from one of them. On this unit that was `main-B`, and `main-A` was
empty, so TECHO5 went there:

1. Amazon's loaders start as always. Their U-Boot reads `bootmode` from `boot.idme` in the `idme` partition and
   starts `/boot/uImage` from the partition it names. It checks no signature.
2. On `main-A` that file is a second U-Boot, wrapped as a kernel. It loads `/boot/kernel` and `/boot/initrd` from there, or
   stops at its prompt for a key on the serial console.
3. The kernel's command line has `techo5.disk=main-A`. With it, userdata and both slots are on `main-A`, whether a card is in
   or not. Every other partition and the boot areas stay read-only, and the node of the whole disk is removed.

`main-B` has to stay: the Wi-Fi firmware and the DSP's audio service come from it at each boot.

Things to know before doing this:

- `main-A` keeps the file system it came with. A new one from a current `mke2fs` has features that Amazon's U-Boot, from 2010,
  probably can't read.
- `knowngood` has to be `main-A` too. While it differs from `bootmode`, the U-Boot counts `otaretrycount` down at
  every start, working or not, and then goes back to the other partition.
- `boot.idme` is one sector: a 16-byte header with a CRC-32, then the text. Both names have the same length, so it can be
  replaced in place. `mfg.idme`, in the same partition, holds the unit's addresses.
- After a reset in the middle of writes, the U-Boot still read all three files without an error (one run).

With the serial console alone, the second U-Boot takes a kernel and a ramdisk over `loady` at 115200 baud. That
took 13 minutes to the running daemon (one run). At 230400 the
data arrives, but the console doesn't come back by itself.

### Without the wires

The serial console's input has no pull-up, so it floats once nothing is connected. Amazon's U-Boot doesn't look for keys
(`bootdelay=0`), but the second one stops for any key, and the running system has a root shell on that line. Both now pull it up
(`UART1_RX`, `0x48002182` = `0x118`), and the image turns SysRq off. Both run on the unit. Five cold starts in a row with the card reader and the serial wires unsoldered all ended on the Wi-Fi. How to check a unit before the wires come off is in [install-doppler.md](install-doppler.md).

A new slot only counts as good when the daemon stays up and `wlan0` is there. If the daemon of a good slot doesn't run, the
image starts SSH by itself, if it was switched on.

## The image

`build-dot-rootfs.py --board doppler` builds the root filesystem, with `init-doppler` as the ramdisk's init
and `rootfs-doppler/` over the common files. Userdata and both slots are in one ext4 file on the card,
`techo5/data.img`, or on `main-A`, and updates go through `slotctl` as on the Dots: a slot that failed its trials was
marked bad and the unit went back to the other one by itself. `init-doppler` makes the eMMC read-only before
anything else, all of it or all but `main-A`.

What the build takes from `build/doppler/` and this repository doesn't have: the kernel's `ath6kl` modules,
TI's DSPLink and three small modules for the current kernel, a tool that sets up the codecs, a stand-in for
`libasound`, and a busybox with `devmem`. From elsewhere it also takes `hciattach` (Alpine's
`bluez-deprecated`) and `PS_ASIC.pst` and `RamPatch.txt` (linux-firmware, `ar3k/1020201`). The kernel, its
device tree and the U-Boot aren't here either. [echo1-linux](https://github.com/denizkoekden/echo1-linux) has the sources of all of that and builds it.

AirPlay 2 needs binaries built for the Cortex-A8: `ARM_CPU=cortex_a8` for TECHO5's `build-shairport-sync.sh`.
The ones in the Dots' release are for the Cortex-A53 and use instructions this CPU doesn't have.

Wi-Fi power save is off in this image (`/etc/techo5/wifi-no-powersave`). With it on, the radio answered 605
to 683 ms late and lost one packet in ten; with it off, 13 ms and none.

## The first unit

- [x] Linux 7.4-rc6 starts from the SD card, and stays up for 30 minutes of idling.
- [x] The seven microphones capture through the DSP, and the mixed signal arrives without gaps.
- [x] The speaker plays through the DSP, without gaps at the 96 ms queue.
- [x] The wake word scores 0.97 on a recorded "Hey Jarvis" and 0.04 on "Okay Nabu", at 4.4 ms of CPU for
      every 20 ms of sound.
- [x] Across a desk, the wake word woke for 3 of 8 synthetic voices saying "Alexa" from a speaker (one run, one volume), and for none of 8
      other sentences. The model alone takes 4 of the 8 clips; two of those were missed through the air.
- [x] The mute cuts the microphones when the daemon sets it: noise in the room goes from a peak of 75 to 15,
      the noise floor, and back.
- [x] The daemon runs and listens, in 44 MB at most, with 143 MB left free in the image.
- [x] Wi-Fi joins a WPA2 network on 5 GHz: 14 to 25 Mbit/s to the unit in three runs, 8.4 from it in one.
- [x] Home Assistant adds it as an ESPHome device, over the encrypted connection.
- [x] A whole voice turn: with "Hey Jarvis", 6 of 6 synthetic voices asking for the time, from a speaker, got the
      answer, with the proxy, AirPlay and Spotify on. With "Alexa" it was 2 or 3 of 6, in a home with other Echos.
- [x] It starts from the card by itself after a reset, and 8 of 8 restarts went without a kernel fault.
- [x] The Bluetooth proxy: Home Assistant lists the unit as a scanner and gets about 30 devices from it.
- [x] Wi-Fi setup over Bluetooth is offered with no network, and the action button allows it (the press was
      injected, and no phone has joined it yet).
- [x] AirPlay 2 from Music Assistant: 7 short gaps in 13 minutes, while the wake word lost 0.1 to 5 of its 50
      frames a second. With soxr's interpolation it stuttered all the way through, so this build uses `vernier`.
- [ ] Playing over Spotify Connect. A phone finds the unit and connects to it, but Spotify refused it the key to the
      track (`error audio key 0 1`), as it does librespot on other devices: see AirPlay and Spotify Connect in TECHO5's
      setup guide.
- [x] A start after a power cut: no noise from the speaker, and the unit comes up on Wi-Fi (one run, with the serial console connected).
- [x] The volume ring and its LEDs, by hand: they run the same way round, and follow the volume a phone sets.
- [x] Bluetooth audio from an iPhone, paired and playing.
- [x] A start after a power cut from the eMMC, with no card in: Amazon's U-Boot goes to `main-A` by itself, and the
      sound is up 30 seconds after the kernel starts (one run).
- [ ] The action button and the mute button, by hand.
- [x] The DSP's echo canceller works ([Sound and volume](#sound-and-volume)). The CPU has no room for the daemon's.
- [ ] The proxy's connections (it advertises them), and Bluetooth audio to another speaker.
- [x] An installer ([install-doppler.md](install-doppler.md)), in QEMU with a copy of this unit's eMMC: the backup, the installation, the start from
      `main-A` and the way back.
- [ ] The installer on another Echo.
