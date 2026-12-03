/* RV32IMC boot ROM: native serial QSPI setup and bounded slot validation.
 *
 * cold reset -> QSPI setup -> A/B/golden validation -> stackless copy/CRC
 *            -> fence.i + ROM seal -> application
 *            -> no usable slot or transport setup failure -> FAIL + WFI
 *
 * Validation uses a DMEM stack, but the assembly copier is stackless: it may
 * overwrite all 16 KiB of DMEM, including the former stack, before jumping.
 * The MMIO boot-control register and immutable ROM binding are supplied by
 * the SoC integration; this source alone does not grant IMEM write access.
 */
#include "image_reader.h"
#include <stddef.h>

#define QSPI_BASE 0x40013000u
#define XIP_BASE 0x10000000u
#define BOOT_CONTROL 0x40000500u
#define BOOT_FAILURE 0x4641494cu
#define QSPI_POLL_LIMIT 200000u

/* Freestanding compiler support for the validator's zeroed local header. */
void *memset(void *destination, int value, size_t count)
{
    unsigned char *p = destination;
    while (count--) *p++ = (unsigned char)value;
    return destination;
}

static volatile uint32_t *reg(uint32_t offset)
{
    return (volatile uint32_t *)(QSPI_BASE + offset);
}
static void failure(void) __attribute__((noreturn));
static void failure(void)
{
    *(volatile uint32_t *)BOOT_CONTROL = BOOT_FAILURE;
    for (;;) __asm__ volatile ("wfi");
}
static int qspi_init(void)
{
    uint32_t attempts, spin, events;
    /* A core-only reset preserves the main-service QSPI state. Revoke XIP
     * before issuing a raw CS0 status command; the native controller rejects
     * such commands while XIP is enabled. The CPU adapter has drained any
     * prior XIP transaction before reopening this reset epoch. */
    *reg(0x20) = 3;
    *reg(0x100) = 0x306;           /* valid three-byte configuration, disabled */
    *reg(0x104) = 4;
    *reg(0x108) = 0x58495021u;
    for (spin = 0; spin < QSPI_POLL_LIMIT; ++spin) {
        if (*reg(0x20) & 2u) return -1;
        if (!(*reg(0x10c) & 1u)) break;
    }
    if (spin == QSPI_POLL_LIMIT) return -1;
    /* This board profile assumes conventional 0x05 status and 0x03 reads.
     * The flash device/capacity must be qualified by the integration.
     */
    for (attempts = 0; attempts < 1024; ++attempts) {
        *reg(0x20) = 3;            /* clear old command events */
        *reg(0x00) = 0x90;         /* one serial RX byte, no address */
        *reg(0x08) = 0x05;         /* flash status */
        *reg(0x14) = 0x51535049u;
        events = 0;
        for (spin = 0; spin < QSPI_POLL_LIMIT; ++spin) {
            events = *reg(0x20);
            if (events & 3u) break;
        }
        if (!(events & 1u) || (events & 2u)) return -1;
        if (!(*reg(0x18) & 1u)) break;
    }
    if (attempts == 1024) return -1;
    *reg(0x100) = 0x307;           /* 0x03, three address bytes, enable */
    *reg(0x104) = 4;
    *reg(0x108) = 0x58495021u;
    for (spin = 0; spin < QSPI_POLL_LIMIT; ++spin) {
        if (*reg(0x10c) & 1u) return 0;
        if (*reg(0x20) & 2u) return -1;
    }
    return -1;
}
static int flash_byte(void *context, uint32_t address, uint8_t *value)
{
    uint32_t word;
    (void)context;
    if (address >= 0x40000u) return -1;
    word = *(volatile uint32_t *)(XIP_BASE + (address & ~3u));
    *value = (uint8_t)(word >> ((address & 3u) * 8u));
    return 0;
}
/* Transfer never returns; a failed second-pass CRC restarts with next slot.
 * The C loop owns first-pass candidate selection; assembly re-enters it only
 * after its independent copy-time CRC detects a changed/corrupt flash read.
 */
extern void boot_copy_and_enter(const struct dh_image *, unsigned next_slot)
    __attribute__((noreturn));
void boot_from_index(unsigned index) __attribute__((noreturn));
void boot_from_index(unsigned index)
{
    static const uint32_t slots[3] = {0x10000u, 0x20000u, 0x30000u};
    struct dh_image image;
    // Invalid header/bounds/CRC or slot-read errors reject only this candidate;
    // preserve deterministic A -> B -> golden fallback before sealing FAIL.
    for (; index < 3; ++index)
        if (dh_validate_slot(flash_byte, 0, 0x40000u, slots[index], &image) == 0)
            boot_copy_and_enter(&image, index + 1);
    failure();
}
void boot_main(void) __attribute__((noreturn));
void boot_main(void)
{
    if (qspi_init()) failure();
    boot_from_index(0);
}
