# IntelSST-DMIC

Internal-microphone driver for Intel laptops on macOS, built on the Intel Smart Sound
Technology (SST / cAVS) DSP. This is a fork of [labrouss/TGLDmic](https://github.com/labrouss/TGLDmic)
adapted for **Raptor Lake** and validated on the machine this collection belongs to.

```
Apps → Core Audio → TGLDmic.driver (HAL plug-in) → TGLDmic.kext → cAVS DSP (SOF) → PDM mics
                       ring buffer + timestamps      boots firmware,    capture pipeline
                                                     sets up DMA        DMIC0 → PCM
```

On hybrid Intel laptops the built-in microphones are not wired to the HDA codec, so
AppleALC / HDAUniversal can only give you speakers and the headset jack. The mics hang
off the Smart Sound DSP. This driver loads Intel's production-signed Sound Open Firmware
image into that DSP, replays the IPC sequence Linux uses to build the DMIC capture
pipeline, and streams PCM into a ring buffer that the Core Audio plug-in exposes as
**Internal Microphone (TGLDmic)**.

## Tested hardware

| | |
|---|---|
| Machine | **MSI Katana 15 B13VFK** (MS-1585), BIOS EC 1585EMS1 |
| CPU / platform | **i7-13620H**, Raptor Lake-P, cAVS 2.5 |
| Mics | 2-channel PDM array on the DSP |
| Audio | HDAUniversal (`NMHDA.kext`) keeps speakers and jack; this driver adds the mics |
| macOS | 26.7.3 (25G342), Darwin 25 |
| State on this machine | `BootResult = OK FW_READY`, `TGLDmicPhase = 4`, `Streaming = No` when idle; Core Audio shows **Internal Microphone (TGLDmic)** as default input |

Upstream platforms are still supported by the same source tree: Comet Lake / Cannon
Lake / Coffee Lake LP (`8086:02C8`, `8086:9DC8`, `8086:06C8`, `8086:A348`) and Tiger Lake
(`8086:A0C8`, `8086:43C8`). Firmware selection is automatic from the detected platform.

## What this fork adds

| Change | Why |
|---|---|
| **Raptor Lake 2-channel DMIC capture** (`sof-rpl.ri`) | the reference laptop has a 2-mic array, not the 4-mic X1 Carbon layout; the topology and channel map had to match |
| DSP-side input gain | the macOS input slider changes a gain stage inside the DSP (Dmic0 volume) with a soft-knee limiter on top, so a loud voice compresses instead of clipping |
| Watchdog with backoff and give-up | a dead DSP is rebuilt (2, 4, 8 s … capped at 60 s); after three failures it stops instead of turning into a firmware reboot loop |
| `tgldmic-probe` in-stream gain cycle | lets you sweep the gain while capturing, without restarting the stream |
| Maintenance scripts (`tools/verify.sh`, `install.sh`, `uninstall.sh`) | one read-only health check and reversible install |

## Install

1. `TGLDmic.kext` → `EFI/OC/Kexts/`, and into `Kernel > Add` **after** the audio driver
   (`NMHDA`/`AppleALC`), then reboot with boot-arg `-tgldmic`.
2. Core Audio plug-in: run `pkg/`'s installer or `sudo hal/install-hal.sh`. It checks
   that the matching kext is loaded before installing `TGLDmic.driver` into
   `/Library/Audio/Plug-Ins/HAL`.
3. System Settings → Sound → Input → **Internal Microphone (TGLDmic)**.

Checks:

```bash
ioreg -l -w0 -c TGLDmic | grep -E '"BootResult"|"TGLDmicPhase"|"Streaming"'
# expect: BootResult = "OK FW_READY", TGLDmicPhase = 4, Streaming = No
tools/verify.sh          # boot-arg, ESP copy, loaded kext, DSP state, plug-in, Core Audio device
./tgldmic-probe 3 probe.wav
```

`tgldmic-probe` prints the frame rate and level: about 48 000 frames/s, −60 dBFS when
quiet, −50…−30 dBFS when talking.

## Build

```bash
make -C kext SDK=/path/to/MacKernelSDK     # TGLDmic.kext (embeds the three .ri images)
make -C hal                                # TGLDmic.driver + tgldmic-probe
tools/set-version.sh X.Y.Z                 # bump version everywhere
sudo tools/install.sh                      # kext → ESP, plug-in → /Library (backs up config.plist)
tools/verify.sh
sudo tools/uninstall.sh --yes              # full removal
```

The firmware is embedded at build time by `tools/gen-fw.py`. Only **Intel
production-signed** images work: the CSME rejects community-signed builds with ROM
error 44.

| Path | What |
|---|---|
| `kext/` | kernel driver `TGLDmic.kext` |
| `hal/` | Core Audio plug-in, `tgldmic-probe`, HAL install/uninstall scripts |
| `pkg/` | installer package sources |
| `firmware/intel/` | `sof-tgl.ri`, `sof-cml.ri`, `sof-rpl.ri` (unmodified, Intel-signed) |
| `linux/` | Linux-side capture and SOF IPC trace tools |
| `captures/` | reference logs/topology (no audio) |
| `tools/` | build and diagnostic helpers |
| `docs/` | `INSTALL.md`, `ARCHITECTURE.md`, `TESTING.md`, `KEXT-README.md` |

Firmware used on this laptop: `sof-rpl.ri` (SHA-256
`294e5a51b1d3fc4ceda57780927c2a2ec95bb5d23477f879a9fb648c6c01cb30`).

## Troubleshooting

```bash
log show --last boot --predicate 'eventMessage CONTAINS "TGLDmic: "' --info
ioreg -l -w0 -c TGLDmic | grep -o '"Log" = .*'    # last 128 log lines, one string
python3 tools/list-audio-devices.py               # is the device published by Core Audio?
```

- **Silent capture**: check `TGLDmicPhase`; 4 with `BootResult = OK` means the pipeline
  is up and the problem is downstream (input device, gain, app permission).
- **Mic not listed**: plug-in not installed or `coreaudiod` not restarted
  (`sudo killall coreaudiod`).
- **Different laptop**: boot an Ubuntu live USB and run
  `sudo bash linux/capture-sof-dmic.sh`, then open an issue with the tarball plus
  `ioreg -l -w0 -c TGLDmic` — the tarball contains no audio.

## Limits

- The DSP is powered only while something records; the first ~120 ms of a session boot
  the firmware. While recording, the HDA PCI device is held in D0 so the HDA driver
  cannot power the DSP down mid-stream.
- Sleep while recording stops the stream cleanly; recording after wake re-boots the DSP.
- Gain and routing are software-side; there is no hardware mixer.

## Credits & licence

Original project: [labrouss/TGLDmic](https://github.com/labrouss/TGLDmic).
Firmware and Linux reference driver: [Sound Open Firmware](https://github.com/thesofproject).
Build system and kext scaffolding: [acidanthera](https://github.com/acidanthera) (MacKernelSDK, Lilu).

BSD-3-Clause ([LICENSE](LICENSE)). The embedded SOF firmware is Intel's, redistributed
unmodified under [firmware/LICENCE.Intel](firmware/LICENCE.Intel).
