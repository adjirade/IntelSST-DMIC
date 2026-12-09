# TGLDmic

<p align="center">
  <img src="assets/tgldmic-icon-256.png?v=2" width="128" alt="TGLDmic logo">
</p>

**Tiger Lake and Comet Lake internal microphone driver for macOS**

On modern Intel laptops the built-in digital microphones connect to the Smart Sound DSP (cAVS), not the HDA codec. AppleALC cannot drive them, so a Hackintosh ends up with no internal mic. TGLDmic boots Intel's signed SOF firmware on that DSP and exposes the mics to macOS as a normal input device: **Internal Microphone (TGLDmic)**. It runs next to AppleHDA/AppleALC, which keep speakers and headset.

Unofficial community project. Not affiliated with Intel, Apple, or any laptop vendor.

## Table of contents

- [Features](#features)
- [Compatibility](#compatibility)
- [Install](#install)
- [How it works](#how-it-works)
- [Building](#building)
- [Tools](#tools)
- [Troubleshooting](#troubleshooting)
- [License](#license)

## Features

- Standard Core Audio input device: shows up in System Settings and any recording app (tested: Voice Memos, QuickTime).
- Stereo 48 kHz, input gain 0-18 dB via the macOS input volume slider, applied in the DSP (Dmic0 volume) with a soft-knee limiter on top so a loud voice compresses instead of clipping.
- Watchdog: if the firmware or the DMA dies mid-session the pipeline is rebuilt instead of staying silent until the next reboot. A failed restart backs off (2, 4, 8 s ... capped at a minute) and gives up after three failures, so a dead DSP cannot turn into a firmware reboot loop; the probe prints the counters.
- DSP is powered only while something records (about 120 ms start-up).
- Repeated recording sessions; coexists with AppleHDA/AppleALC.
- Installer package for the Core Audio plug-in that checks the kext version first.
- Dual architecture support: Intel cAVS 2.5 (Tiger Lake) and cAVS 1.8 (Comet Lake / Cannon Lake / Coffee Lake).

## Compatibility

| | |
|---|---|
| Supported (Comet Lake / CFL) | Intel Smart Sound DSP `8086:02C8`: Comet Lake LP (10th-gen Core, e.g. Lenovo ThinkPad X1 Carbon Gen 7 i7-10710U / i5-10210U). Intel Smart Sound DSP `8086:9DC8`: Cannon Lake / Whiskey Lake LP (e.g. ThinkPad X1 Carbon Gen 7 i7-8565U). Intel Smart Sound DSP `8086:06C8`, `8086:A348`: Comet Lake-H, Coffee Lake-H. |
| Supported (Tiger Lake) | Intel Smart Sound DSP `8086:A0C8`: Tiger Lake LP (11th-gen Core, UP3/UP4). Intel Smart Sound DSP `8086:43C8`: Tiger Lake H. |
| Tested hardware | Lenovo ThinkPad X1 Carbon Gen 7 (Comet Lake i7-10710U, 4 PDM mics, ALC285). HP EliteBook 840 G8 (Tiger Lake i5-1135G7, 4 PDM mics, ALC285). MSI Katana 15 B13VFK (Raptor Lake-H i7-13620H, 4 PDM mics, ALC256, 8 GB RTX 4060, 16 GB RAM, 1920x1080 144Hz, macOS 26.7.3). |
| macOS | Ventura, Sonoma, Sequoia, Tahoe tested / supported. |
| Audio driver | Works next to AppleALC/AppleHDA or HDAUniversal (speakers and headset stay with them). |

Device-id spoof: OpenCore configs usually spoof the audio controller as `34C8` or `9DC8` for AppleALC. TGLDmic matches those spoof IDs too, detects the underlying hardware platform family, and boots the matching Intel-signed SOF firmware (`sof-cml.ri` for Comet Lake or `sof-tgl.ri` for Tiger Lake).

## Install

Download both files from Releases:

| File | What |
|---|---|
| `TGLDmic-<version>-kext.zip` | `TGLDmic.kext` for OpenCore + test tools |
| `TGLDmic-<version>.pkg` | Installer for the Core Audio plug-in |

1. Add `TGLDmic.kext` to `EFI/OC/Kexts` and to `Kernel > Add` in `config.plist`, after AppleALC.
2. Add `-tgldmic` to `boot-args` and reboot.
3. Run `TGLDmic-<version>.pkg`. It checks that the matching kext is loaded before installing.
4. Pick **Internal Microphone (TGLDmic)** under **System Settings -> Sound -> Input**.

Full steps, troubleshooting and removal: [docs/INSTALL.md](docs/INSTALL.md).

## How it works

```
Apps -> Core Audio -> TGLDmic.driver (HAL plug-in) -> TGLDmic.kext -> Smart Sound DSP (SOF) -> PDM mics
                        ring buffer + timestamps      boots firmware,      capture pipeline
                                                      sets up DMA          DMIC0 -> PCM
```

The kext loads the Intel-signed SOF firmware into the DSP, replays the IPC messages Linux uses to build the DMIC capture pipeline, and streams the audio into a ring buffer by DMA. The HAL plug-in maps that ring and presents it to Core Audio. Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

```mermaid
flowchart LR
    A[Apps] --> B[Core Audio]
    B --> C[TGLDmic.driver HAL plug-in]
    C --> D[TGLDmic.kext]
    D --> E[Smart Sound DSP SOF]
    E --> F[PDM mics]
    D -->|DMA| C
    E -->|IPC firmware boot| D
```

## Your laptop is not working?

The pipeline setup is recorded from the reference machine. If the mic stays silent on your laptop:

1. Boot an Ubuntu live USB and run `sudo bash linux/capture-sof-dmic.sh`. It records no audio into the tarball.
2. Open an issue with the tarball and `ioreg -l -w0 -c TGLDmic` from macOS.

Debug boot args and test procedures: [docs/TESTING.md](docs/TESTING.md).

## Building

GitHub Actions builds both files on every push, and attaches them to a Release for `v*` tags. Locally on macOS with Xcode command-line tools and MacKernelSDK:

```bash
make -C kext SDK=/path/to/MacKernelSDK
make -C hal
```

`tools/set-version.sh X.Y.Z` sets the version in every place.

Maintenance:

```bash
# as root
tools/install.sh          # kext -> ESP, plug-in -> /Library (backs up config.plist)
tools/verify.sh           # boot-arg, ESP copy, loaded kext, DSP state, Core Audio device
# as root
tools/uninstall.sh --yes  # removes the kext, -tgldmic and the plug-in
make -C hal test           # 2 s capture self-test (frame count, peak >= -0.5 dBFS = saturation, clipped samples)
```

| Path | What |
|---|---|
| `kext/` | Kernel driver `TGLDmic.kext` |
| `hal/` | Core Audio plug-in `TGLDmic.driver`, `tgldmic-probe` |
| `pkg/` | Installer package sources |
| `firmware/` | Intel-signed SOF firmware embedded in the kext |
| `linux/` | Capture tool and IPC extractor |
| `captures/` | Reference captures (logs, NHLT, topology; no audio) |
| `tools/` | Build and diagnostic helpers |
| `docs/` | Install, testing, architecture |

## Credits

- labrouss - for the original TGLDmic
- Sound Open Firmware - the DSP firmware and the Linux driver this work is based on
- acidanthera - MacKernelSDK, OpenCore, AppleALC

## Screenshot

![Desktop screenshot](assets/screenshots/desktop.png)

## License

TGLDmic is BSD-3-Clause ([LICENSE](LICENSE)). The embedded SOF firmware is Intel's, redistributed unmodified under [firmware/LICENCE.Intel](firmware/LICENCE.Intel).
"""
instructions">
Expand TGLDmic README with full detail.