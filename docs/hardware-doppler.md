# Echo 1st gen (2014) — `doppler`

> **In development, on one unit.** The daemon runs on it: wake word, microphones and the speaker's path.
> There is no image and no installer yet, and nothing here touches the unit's eMMC. [The first
> unit](#the-first-unit) has what was measured and what is open.

The Echo 1st gen shares nothing with the MediaTek Echos. It is an OMAP3: one Cortex-A8 core, 256 MB of
RAM, and a DSP that the microphones and the speaker hang off. TECHO5 runs on it with a mainline kernel
started from an SD card, and with a daemon build of its own (`-tags dot,doppler`).

## Identity

| Item | Value |
|---|---|
| Model (on the label) | SK705DI (2014) |
| Board name in Amazon's firmware | `doppler`, also `misto` |
| Mainline device tree | `omap3-echo.dts` (André Hentschel), in Linux since 5.6 |

## Board

| Item | Value |
|---|---|
| SoC | TI DM3725, one Cortex-A8 (600 MHz under the mainline kernel) and a C64x+ DSP, a GP part: its ROM runs unsigned loaders from an SD card |
| Memory | 256 MB LPDDR, of which the mainline kernel has 179 MB: the rest is the DSP's |
| Storage | 4 GB eMMC |
| Microphones | 7, read by the DSP |
| Speaker | TI `TLV320AIC32x4` on i2c, fed by the DSP |
| Ring | 12 RGB LEDs on four TI LP5523, in the kernel as multicolor LEDs `q1:channel0` to `q4:channel2` |
| Buttons | action (`gpio-keys`, 138), mute, and the volume ring, a rotary encoder (`REL_X`) |
| Mute | a hardware latch. The kernel reports its state as `KEY_MUTE`; software switches it over outputs of two of the LP5523 |
| Wi-Fi / Bluetooth | Qualcomm QCA6234: `ath6kl` on SDIO (AR6004 hw3.0), with the firmware and calibration data of the unit's own Fire OS. That data gives every unit the same placeholder address, so the daemon makes its own from the eMMC's CID; `wlan0` still goes out with the placeholder, which `ath6kl` can't change |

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

The DSP has to run at 660 MHz. At the 520 MHz the first stage loader leaves it at, it drops
microphone frames whenever the speaker plays.

## Memory

With Amazon's own first stage loader, RAM loses bits once the mainline kernel lets it refresh itself
in idle: the clock enable pin is never connected, and only a quarter of the RAM is told to refresh. A unit
crashed after five minutes of idling until both were set right from U-Boot:

```
mw.w 0x48002262 0x18; mw.l 0x6d00008c 0x20
```

With them, it idled for 30 minutes on two kernels.

## Boot

From an SD card, wired to the pads under the rubber foot
([echoroot](https://gitlab.com/AndreRH/echoroot) and
[echoroot2026](https://github.com/pzbitskiy/echoroot2026) describe them). The eMMC isn't written to.
Without the card, the unit starts Amazon's system as before.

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
- [x] The daemon runs and listens, in 44 MB at most, with about 87 MB left free.
- [x] Wi-Fi scans on 2.4 and 5 GHz.
- [x] Bluetooth attaches over UART3 (`hciattach` with `ath3k`). Low energy scans fail so far: the chip says
      it is Bluetooth 3.0.
- [ ] Joining a Wi-Fi network, Home Assistant, a voice turn.
- [ ] The ring: which LED is which, and which way round they run.
- [ ] The buttons and the volume ring, on the unit.
- [ ] The echo canceller. The DSP's own takes little out, and the CPU has no room for the daemon's.
- [ ] Bluetooth audio and low energy, the sign-in hotspot, an image and an installer.
