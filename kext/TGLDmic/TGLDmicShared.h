// Interface shared by TGLDmic.kext (TGLDmicUserClient) and TGLDmic.driver (HAL plug-in).
#pragma once

#define kTGLDmicServiceClass   "TGLDmic"
#define kTGLDmicUserClientType 0          // IOServiceOpen type
#define kTGLDmicRingMemoryType 0          // IOConnectMapMemory64 type: the 64 KB capture ring (read-only)

enum {
    kTGLDmicMethodGetInfo     = 0,   // out: version, state bits, rate, channels, ring bytes, frame bytes
    kTGLDmicMethodStart       = 1,   // out: none. Boots the DSP if needed and starts the DMIC pipeline
    kTGLDmicMethodStop        = 2,   // out: none
    kTGLDmicMethodGetPosition = 3,   // out: DMA write position in ring (bytes), mach_absolute_time, generation
    kTGLDmicMethodSetGain     = 4,   // in: DMIC0 IN volume, Q8.16 linear (0x10000 = 0 dB); 0 while idle
    kTGLDmicMethodGetStats    = 5,   // out: restarts, last restart (1 ok, 2 failed, 3 gave up), dsp alive,
                                     //      clients, failed-restart streak, watchdog ticks skipped
    kTGLDmicMethodCount
};

enum {
    kTGLDmicStateDspUp     = 1u << 0,
    kTGLDmicStateStreaming = 1u << 1,
    kTGLDmicStateService   = 1u << 2,
};

#define kTGLDmicInterfaceVersion 1
#define kTGLDmicVersionString    "0.9.0"   // kept in sync with Info.plist by tools/set-version.sh
// Ring format: S32_LE, 2 interleaved channels (kChannels/kFrameBytes from TGLDmic::GetInfo), 48 kHz.
