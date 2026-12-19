<p align="center">
  <img src="assets/tgldmic-icon-256.png" width="200" alt="TGLDmic logo">
</p>

<h1 align="center">TGLDmic</h1>

<p align="center"><a href="https://hits.sh/github.com/adjirade/IntelSST-DMIC/"><img src="https://hits.sh/github.com/adjirade/IntelSST-DMIC.svg?view=today-total&style=flat-square&label=visits" alt="visits"></a></p>

<p align="center"><b>Tiger Lake, Comet Lake &amp; Raptor Lake microphone driver for macOS</b><br>
Internal digital microphones (DMIC) of Intel laptops via the Intel Smart Sound DSP (SOF)</p>

> [!NOTE]
> **This fork is adapted from [labrouss/TGLDmic](https://github.com/labrouss/TGLDmic) and developed/tested on the MSI Katana 15 B13VFK (Raptor Lake-P, i7-13620H).** It introduces cAVS 1.8 and Raptor Lake-P support, dynamic core power gating, embedded Intel production SOF v2.2 firmware (`sof-cml.ri` & `sof-tgl.ri`), persistent DSP sessions, dynamic input stream allocation, and 4-channel microphone routing modes.

> Unofficial community project. Not affiliated with or endorsed by Intel, Apple or any laptop vendor.

On modern Intel laptops (Tiger Lake, Comet Lake, Whiskey Lake, etc.) the built-in digital microphones are not wired to the HDA codec but to the
Smart Sound DSP (cAVS), so AppleALC cannot make them work and hackintoshes end up without an internal mic.
TGLDmic boots Intel's signed SOF firmware on that DSP and exposes the mics to macOS as a normal input device,
**Internal Microphone (TGLDmic)**. It runs next to AppleHDA/AppleALC, which keep speakers and headset.

## Features
- Standard Core Audio input device: shows up in System Settings and any recording app (tested: Voice Memos, QuickTime)
- Publishes an input data source `imic` ("Internal Microphone") as a `dsrc` control, the form CoreSpeech
  (Siri, dictation) expects from a built-in mic; added in 0.9.2, idea from [DMICadapt](https://github.com/artem3333kot/DMICadapt)
- 10 Hz DC blocker before the limiter, so the PDM offset does not eat headroom (0.9.2)
- `-tgldmicoff` boot-arg disables the driver without editing `config.plist` (0.9.3)
- The plug-in logs a warning when its version does not match the loaded kext (0.9.3)
- Stereo 48 kHz, input gain 0–18 dB via the macOS input volume slider, applied in the DSP (Dmic0 volume)
  with a soft-knee limiter on top so a loud voice compresses instead of clipping
- Watchdog: if the firmware or the DMA dies mid-session the pipeline is rebuilt instead of staying silent
  until the next reboot. A failed restart backs off (2, 4, 8 s … capped at a minute) and gives up after
  three failures, so a dead DSP cannot turn into a firmware reboot loop; the probe prints the counters
- DSP boots once, then stays running between recordings (0.9.4): the fragile DMA boot no longer happens on every call
- Repeated recording sessions; coexists with AppleHDA/AppleALC
- Installer package for the Core Audio plug-in that checks the kext version first
- Dual architecture support: Intel cAVS 2.5 (Tiger Lake) & cAVS 1.8 (Comet Lake / Cannon Lake / Coffee Lake)

## Compatibility
| | |
|---|---|
| Supported (Comet Lake / CFL) | Intel Smart Sound DSP `8086:02C8`: Comet Lake **LP** (10th-gen Core, e.g. **Lenovo ThinkPad X1 Carbon Gen 7** i7-10710U / i5-10210U)<br>Intel Smart Sound DSP `8086:9DC8`: Cannon Lake / Whiskey Lake **LP** (e.g. ThinkPad X1 Carbon Gen 7 i7-8565U)<br>Intel Smart Sound DSP `8086:06C8`, `8086:A348`: Comet Lake-H, Coffee Lake-H |
| Supported (Tiger Lake) | Intel Smart Sound DSP `8086:A0C8`: Tiger Lake **LP** (11th-gen Core, UP3/UP4)<br>Intel Smart Sound DSP `8086:43C8`: Tiger Lake **H** |
| Supported (Raptor Lake) | Intel Smart Sound DSP `8086:51CA`: Raptor Lake-P (13th-gen Core, e.g. i7-13620H) |
| Tested hardware | **MSI Katana 15 B13VFK (MS-1585)** — Intel Core i7-13620H, internal DMIC via TGLDmic, stereo 48 kHz input, paired with HDAUniversal for speakers |
| OS tested | macOS 26.7.3 (25G342), Tahoe; Ventura, Sonoma and Sequoia supported |
| Audio driver | Works next to **AppleALC/AppleHDA** or **HDAUniversal** (speakers and headset stay with them) |

## Tested device

| | |
|---|---|
| Laptop | MSI Katana 15 B13VFK (MS-1585) |
| CPU | Intel Core i7-13620H — 6 P-cores + 4 E-cores, 10 cores / 16 threads |
| Memory | 16 GB DDR5-5200 |
| GPU | NVIDIA GeForce RTX 4060 Laptop GPU, 8 GB |
| Storage | 1 TB Samsung MZVL41T0HBLB NVMe SSD |
| Display | 1920 × 1080, 144 Hz |
| OS | macOS 26.7.3 (25G342), SMBIOS MacBookPro16,2 |

> **Device-id spoof:** OpenCore configs usually spoof the audio controller as `34C8` or `9DC8` for AppleALC.
> TGLDmic matches those spoof IDs too, detects the underlying hardware platform family, and boots the matching Intel-signed SOF firmware (`sof-cml.ri` for Comet Lake or `sof-tgl.ri` for Tiger Lake).

## Install
Download both files from [Releases](../../releases):

| File | What |
|---|---|
| `TGLDmic-<version>-kext.zip` | `TGLDmic.kext` for OpenCore + test tools |
| `TGLDmic-<version>.pkg` | Installer for the Core Audio plug-in |

1. Add `TGLDmic.kext` to `EFI/OC/Kexts` and to `Kernel > Add` in `config.plist`, **after AppleALC**.
2. Add `-tgldmic` to `boot-args` and reboot.
3. Run `TGLDmic-<version>.pkg`. It checks that the matching kext is loaded before installing.
4. Pick **Internal Microphone (TGLDmic)** under **System Settings → Sound → Input**.

Full steps, troubleshooting and removal: [docs/INSTALL.md](docs/INSTALL.md).

## How it works
```
 Apps ─▶ Core Audio ─▶ TGLDmic.driver (HAL plug-in) ─▶ TGLDmic.kext ─▶ Smart Sound DSP (SOF) ─▶ PDM mics
                         ring buffer + timestamps      boots firmware,      capture pipeline
                                                       sets up DMA          DMIC0 → PCM
```
The kext loads the Intel-signed SOF firmware into the DSP, replays the IPC messages Linux uses to
build the DMIC capture pipeline, and streams the audio into a ring buffer by DMA. The HAL plug-in
maps that ring and presents it to Core Audio. Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Your laptop is not working?
The pipeline setup is recorded from the reference machine. If the mic stays silent on your laptop:
1. Boot an Ubuntu live USB and run `sudo bash linux/capture-sof-dmic.sh`. It records no audio into the tarball.
2. Open an issue with the tarball and `ioreg -l -w0 -c TGLDmic` from macOS.

Debug boot args and test procedures: [docs/TESTING.md](docs/TESTING.md).

## Building
GitHub Actions builds both files on every push, and attaches them to a Release for `v*` tags.
Locally on macOS with Xcode command-line tools and [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK):

    make -C kext SDK=/path/to/MacKernelSDK
    make -C hal

`tools/set-version.sh X.Y.Z` sets the version in every place.

Maintenance:

    sudo tools/install.sh          # kext -> ESP, plug-in -> /Library (backs up config.plist)
    tools/verify.sh                # boot-arg, ESP copy, loaded kext, DSP state, Core Audio device
    sudo tools/uninstall.sh --yes  # removes the kext, -tgldmic and the plug-in
    make -C hal test               # 2 s capture self-test (frame count, peak >= -0.5 dBFS = saturation, clipped samples)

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
- [labrouss](https://github.com/labrouss) - for the original TGLDmic
- [Sound Open Firmware](https://github.com/thesofproject) — the DSP firmware and the Linux driver this work is based on
- [acidanthera](https://github.com/acidanthera) — MacKernelSDK, OpenCore, AppleALC

## Licence
TGLDmic is BSD-3-Clause ([LICENSE](LICENSE)). The embedded SOF firmware is Intel's, redistributed
unmodified under [firmware/LICENCE.Intel](firmware/LICENCE.Intel).
