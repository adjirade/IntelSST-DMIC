// tgldmic-probe: talk to TGLDmic.kext directly (no Core Audio) - start the DMIC pipeline,
// read N seconds from the shared ring, print per-channel levels and optionally write a WAV.
//   tgldmic-probe [seconds] [out.wav] [gainRaw]
// gainRaw (optional, hex or decimal) sets the Dmic0 volume for the run: Q8.16 linear, 0x10000 = 0 dB.
#include <IOKit/IOKitLib.h>
#include <mach/mach_time.h>
#include <math.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "../kext/TGLDmic/TGLDmicShared.h"

#define RING_FRAMES 8192u
#define FULL_SCALE 2147483648.0
// "at full scale" for the saturation report: -0.009 dBFS, so a sample the DSP clamped to the int32
// limits is counted even though 20*log10() would round it to 0.0 dBFS.
#define SAT_LEVEL 0.999

static void wav_header(FILE *f, uint32_t frames) {
    uint32_t data = frames * 8, riff = 36 + data, fmtlen = 16, rate = 48000, brate = rate * 8;
    uint16_t pcm = 1, ch = 2, align = 8, bits = 32;
    fwrite("RIFF", 1, 4, f); fwrite(&riff, 4, 1, f); fwrite("WAVEfmt ", 1, 8, f); fwrite(&fmtlen, 4, 1, f);
    fwrite(&pcm, 2, 1, f); fwrite(&ch, 2, 1, f); fwrite(&rate, 4, 1, f); fwrite(&brate, 4, 1, f);
    fwrite(&align, 2, 1, f); fwrite(&bits, 2, 1, f); fwrite("data", 1, 4, f); fwrite(&data, 4, 1, f);
}

int main(int argc, char **argv) {
    double seconds = argc > 1 ? atof(argv[1]) : 3.0;
    const char *wav = argc > 2 ? argv[2] : NULL;
    io_service_t svc = IOServiceGetMatchingService(MACH_PORT_NULL, IOServiceMatching(kTGLDmicServiceClass));
    if (!svc) { fprintf(stderr, "TGLDmic service not found (kext loaded? boot-arg -tgldmic?)\n"); return 1; }
    io_connect_t c;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), kTGLDmicUserClientType, &c);
    IOObjectRelease(svc);
    if (kr) { fprintf(stderr, "IOServiceOpen: 0x%x\n", kr); return 1; }

    uint64_t info[6] = {0}; uint32_t n = 6;
    kr = IOConnectCallScalarMethod(c, kTGLDmicMethodGetInfo, NULL, 0, info, &n);
    printf("info: kr=0x%x version %llu state 0x%llx rate %llu ch %llu ring %llu frame %llu\n",
           kr, info[0], info[1], info[2], info[3], info[4], info[5]);

    mach_vm_address_t addr = 0; mach_vm_size_t size = 0;
    kr = IOConnectMapMemory64(c, kTGLDmicRingMemoryType, mach_task_self(), &addr, &size, kIOMapAnywhere);
    if (kr) { fprintf(stderr, "map ring: 0x%x\n", kr); return 1; }
    const int32_t *ring = (const int32_t *)addr;
    printf("ring mapped at 0x%llx, %llu bytes\n", addr, size);

    kr = IOConnectCallScalarMethod(c, kTGLDmicMethodStart, NULL, 0, NULL, NULL);
    printf("start: 0x%x\n", kr);
    if (kr) return 1;

    uint64_t st[6] = {0}; uint32_t ns = 6;
    if (!IOConnectCallScalarMethod(c, kTGLDmicMethodGetStats, NULL, 0, st, &ns))
        printf("stats: watchdog restarts %llu, last 0x%llx, dsp %llu, clients %llu, failed streak %llu, "
               "checks skipped %llu\n", st[0], st[1], st[2], st[3], st[4], st[5]);

    // "cycle": one continuous stream, gain changed every segment, so ambient drift cannot fake a step.
    if (argc > 1 && strcmp(argv[1], "cycle") == 0) {
        uint32_t gains[8] = { 0x10000u, 0x8000u, 0x4000u, 0x10000u };
        unsigned nGains = argc > 2 ? 0 : 4;
        for (int a = 2; a < argc && nGains < 8; a++) gains[nGains++] = (uint32_t)strtoull(argv[a], NULL, 0);
        uint32_t last = UINT32_MAX;
        for (unsigned g = 0; g < nGains; g++) {
            uint64_t raw = gains[g];
            IOConnectCallScalarMethod(c, kTGLDmicMethodSetGain, &raw, 1, NULL, NULL);
            usleep(300000);                                   // settle
            double ss = 0, pk = 0; uint32_t n = 0, sat = 0;
            for (int poll = 0; poll < 80; poll++) {            // ~0.8 s
                usleep(10000);
                uint64_t out[3] = {0}; uint32_t m = 3;
                if (IOConnectCallScalarMethod(c, kTGLDmicMethodGetPosition, NULL, 0, out, &m)) break;
                uint32_t pos = (uint32_t)(out[0] / 8) % RING_FRAMES;
                if (last == UINT32_MAX) { last = pos; continue; }
                uint32_t avail = (pos + RING_FRAMES - last) % RING_FRAMES;
                for (uint32_t i = 0; i < avail; i++) {
                    double x = ring[((last + i) % RING_FRAMES) * 2] / FULL_SCALE;
                    ss += x * x; n++;
                    if (fabs(x) > pk) pk = fabs(x);
                    if (fabs(x) >= SAT_LEVEL) sat++;
                }
                last = pos;
            }
            printf("gain 0x%05x: rms %6.2f dBFS  peak %6.2f dBFS  clip %u  (%u frames)\n", gains[g],
                   n ? 20 * log10(sqrt(ss / n)) : -999.0, pk ? 20 * log10(pk) : -999.0, sat, n);
        }
        IOConnectCallScalarMethod(c, kTGLDmicMethodStop, NULL, 0, NULL, NULL);
        IOServiceClose(c);
        return 0;
    }

    if (argc > 3) {
        uint64_t raw = strtoull(argv[3], NULL, 0), none = 0;
        kr = IOConnectCallScalarMethod(c, kTGLDmicMethodSetGain, &raw, 1, NULL, NULL);
        printf("gain 0x%llx: 0x%x\n", raw, kr);
        (void)none;
    }

    uint32_t total = (uint32_t)(seconds * 48000), got = 0, last = UINT32_MAX;
    int32_t *buf = calloc(total, 8);
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    uint64_t t0 = mach_absolute_time(), polls = 0;
    while (got < total) {
        usleep(10000);
        uint64_t out[3] = {0}; uint32_t m = 3;
        if (IOConnectCallScalarMethod(c, kTGLDmicMethodGetPosition, NULL, 0, out, &m)) { fprintf(stderr, "position failed\n"); break; }
        uint32_t pos = (uint32_t)(out[0] / 8) % RING_FRAMES;
        if (last == UINT32_MAX) { last = pos; continue; }
        uint32_t avail = (pos + RING_FRAMES - last) % RING_FRAMES;
        for (uint32_t i = 0; i < avail && got < total; i++, got++)
            memcpy(buf + got * 2, ring + ((last + i) % RING_FRAMES) * 2, 8);
        last = pos; polls++;
    }
    double el = (double)(mach_absolute_time() - t0) * tb.numer / tb.denom / 1e9;
    IOConnectCallScalarMethod(c, kTGLDmicMethodStop, NULL, 0, NULL, NULL);
    printf("captured %u frames in %.2f s (%.0f frames/s, %llu polls)\n", got, el, got / el, polls);

    for (int ch = 0; ch < 2; ch++) {
        double ss = 0, pk = 0; uint32_t sat = 0;
        for (uint32_t i = 0; i < got; i++) {
            double x = buf[i * 2 + ch] / FULL_SCALE; ss += x * x;
            if (fabs(x) > pk) pk = fabs(x);
            if (fabs(x) >= SAT_LEVEL) sat++;
        }
        double rms = got ? sqrt(ss / got) : 0;
        printf("  ch%d: rms %6.2f dBFS  peak %6.2f dBFS  clip %u\n", ch, rms > 0 ? 20 * log10(rms) : -999,
               pk > 0 ? 20 * log10(pk) : -999, sat);
    }
    if (wav) {
        FILE *f = fopen(wav, "wb");
        if (f) { wav_header(f, got); fwrite(buf, 8, got, f); fclose(f); printf("wrote %s\n", wav); }
    }
    IOServiceClose(c);
    return 0;
}
