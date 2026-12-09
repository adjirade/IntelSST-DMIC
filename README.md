# TGLDmic

<p align="center">
  <img src="assets/tgldmic-icon-256.png?v=2" width="128" alt="TGLDmic logo">
</p>

**Tiger Lake and Comet Lake internal microphone driver for macOS**

On modern Intel laptops the built-in digital microphones connect to the Smart Sound DSP (cAVS), not the HDA codec. AppleALC cannot drive them, so a Hackintosh ends up with no internal mic. TGLDmic boots Intel's signed SOF firmware on that DSP and exposes the mics to macOS as a normal input device: **Internal Microphone (TGLDmic)**. It runs next to AppleHDA/AppleALC, which keep speakers and headset.

Unofficial community project. Not affiliated with Intel, Apple, or any laptop vendor.

## Features

- Standard Core Audio input device, visible in System Settings and recording apps.
- Stereo 48 kHz, input gain 0-18 dB via the macOS input volume slider.
- Soft-knee limiter to avoid clipping.
- Watchdog rebuilds the pipeline if firmware or DMA dies.
- DSP powered only while recording (about 120 ms start-up).
- Works next to AppleHDA/AppleALC.
- Dual architecture: Intel cAVS 2.5 (Tiger Lake) and cAVS 1.8 (Comet Lake / Cannon Lake / Coffee Lake).

## Compatibility

| Platform | DSP IDs |
|---|---|
| Comet Lake LP | 8086:02C8 |
| Cannon Lake / Whiskey Lake LP | 8086:9DC8 |
| Comet Lake-H / Coffee Lake-H | 8086:06C8, 8086:A348 |
| Tiger Lake LP | 8086:A0C8 |
| Tiger Lake H | 8086:43C8 |

Tested hardware:
- Lenovo ThinkPad X1 Carbon Gen 7 (Comet Lake i7-10710U)
- HP EliteBook 840 G8 (Tiger Lake i5-1135G7)
- MSI Katana 15 B13VFK (Raptor Lake-H i7-13620H)

macOS: Ventura, Sonoma, Sequoia, Tahoe.

## Install

1. Add `TGLDmic.kext` to `EFI/OC/Kexts` and `Kernel > Add` in `config.plist`, after AppleALC.
2. Add `-tgldmic` to `boot-args` and reboot.
3. Install the Core Audio plug-in (`TGLDmic.driver`).
4. Select **Internal Microphone (TGLDmic)** in System Settings -> Sound -> Input.

Full steps: [docs/INSTALL.md](docs/INSTALL.md)

## How it works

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

The kext loads Intel's signed SOF firmware into the DSP, replays the IPC messages Linux uses to build the DMIC capture pipeline, and streams audio into a ring buffer by DMA. The HAL plug-in maps that ring and presents it to Core Audio.

## Build

```bash
make -C kext SDK=/path/to/MacKernelSDK
make -C hal
```

## Tools

- `tools/install.sh`: install kext and plug-in.
- `tools/verify.sh`: check boot-arg, ESP copy, loaded kext, DSP state, Core Audio device.
- `tools/uninstall.sh`: remove kext, boot-arg, and plug-in.

## License

BSD-3-Clause. See [LICENSE](LICENSE). Embedded SOF firmware is Intel's, redistributed unmodified.
"""
instructions">
Rewrite TGLDmic README without copying from upstream. Keep tested hardware and flowchart.