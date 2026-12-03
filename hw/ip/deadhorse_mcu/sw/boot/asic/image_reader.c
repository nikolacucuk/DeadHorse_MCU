/* Versioned, bounded, CRC-32/ISO-HDLC image validation.
 *
 * header -> validate bounds/header CRC -> payload CRC and padding -> publish
 *
 * No flash byte is addressed outside its selected 64 KiB slot. This does not
 * initialize QSPI, provide recovery, authenticate, authorize writes or start
 * a CPU. A failed load may have written a partial image and must not execute.
 * The production ROM retries another slot on validation/read failure; the
 * caller still owns reset hold, destination-write authority and fence.i.
 */
#include "image_reader.h"

#define SLOT_BYTES 0x10000u
#define FLASH_MIN 0x40000u
#define HEADER_BYTES 64u
#define BANK_BYTES 16384u
#define IMEM_BASE 0x20000000u
#define DMEM_BASE 0x20004000u
#define MAGIC 0x314d4844u

static uint32_t crc_byte(uint32_t crc, uint8_t byte)
{
    unsigned bit;
    crc ^= byte;
    for (bit = 0; bit < 8; ++bit)
        crc = (crc >> 1) ^ ((0u - (crc & 1u)) & 0xedb88320u);
    return crc;
}

int dh_validate_slot(dh_flash_read_byte read_byte, void *context,
                     uint32_t flash_size, uint32_t slot, struct dh_image *image)
{
    uint32_t h[16] = {0}, header_crc = 0xffffffffu, payload_crc = 0xffffffffu;
    uint32_t i, instruction_end, data_end;
    uint8_t byte;
    struct dh_image candidate;

    if (!read_byte || !image || flash_size < FLASH_MIN ||
        (slot != 0x10000u && slot != 0x20000u && slot != 0x30000u) ||
        slot > flash_size || flash_size - slot < SLOT_BYTES)
        return -1;

    for (i = 0; i < HEADER_BYTES; ++i) {
        if (read_byte(context, slot + i, &byte)) return -2;
        h[i / 4u] |= (uint32_t)byte << (8u * (i % 4u));
        header_crc = crc_byte(header_crc, (i >= 52u && i < 56u) ? 0u : byte);
    }
    if (h[0] != MAGIC || h[1] != 1u || h[2] != HEADER_BYTES || h[3] ||
        h[14] || h[15] || (~header_crc) != h[13] ||
        h[5] < 2u || h[5] > h[6] || h[6] > BANK_BYTES ||
        h[7] > h[8] || h[8] > BANK_BYTES ||
        (h[4] & 1u) || h[4] < IMEM_BASE ||
        h[4] - IMEM_BASE > h[5] - 2u || h[9] != HEADER_BYTES)
        return -1;
    instruction_end = HEADER_BYTES + h[5];
    data_end = (instruction_end + 3u) & ~3u;
    if (h[10] != data_end) return -1;
    data_end += h[7];
    if (h[11] != ((data_end + 3u) & ~3u) || h[11] > SLOT_BYTES)
        return -1;

    for (i = HEADER_BYTES; i < h[11]; ++i) {
        if (read_byte(context, slot + i, &byte)) return -2;
        if (((i >= instruction_end && i < h[10]) || i >= data_end) && byte)
            return -1;
        payload_crc = crc_byte(payload_crc, byte);
    }
    if ((~payload_crc) != h[12]) return -1;
    candidate.slot = slot;
    candidate.entry = h[4];
    candidate.instruction_offset = h[9];
    candidate.instruction_length = h[5];
    candidate.instruction_size = h[6];
    candidate.data_offset = h[10];
    candidate.data_length = h[7];
    candidate.data_size = h[8];
    candidate.total_length = h[11];
    candidate.payload_crc = h[12];
    *image = candidate;
    return 0;
}

int dh_select_image(dh_flash_read_byte read_byte, void *context,
                    uint32_t flash_size, struct dh_image *image)
{
    static const uint32_t slots[3] = {0x10000u, 0x20000u, 0x30000u};
    int saw_io_error = 0;
    unsigned i;
    if (!image) return -1;
    for (i = 0; i < 3; ++i) {
        int status = dh_validate_slot(read_byte, context, flash_size, slots[i], image);
        if (!status) return 0;
        if (status == -2) saw_io_error = 1;
    }
    return saw_io_error ? -2 : -1;
}

int dh_load_slot(dh_flash_read_byte read_byte, void *flash_context,
                 dh_memory_write_byte write_byte, void *memory_context,
                 uint32_t flash_size, uint32_t slot, struct dh_image *image)
{
    struct dh_image candidate;
    uint32_t i, crc = 0xffffffffu;
    uint8_t byte;
    int status;
    if (!write_byte || !image) return -1;
    status = dh_validate_slot(read_byte, flash_context, flash_size, slot, &candidate);
    if (status) return status;

    /* A second pass checks the exact source bytes sent to the memory writer.
     * The caller must prevent execution until this check and fence.i complete.
     */
    for (i = HEADER_BYTES; i < candidate.total_length; ++i) {
        if (read_byte(flash_context, slot + i, &byte)) return -2;
        crc = crc_byte(crc, byte);
        if (i < candidate.instruction_offset + candidate.instruction_length) {
            if (write_byte(memory_context, IMEM_BASE + i - HEADER_BYTES, byte)) return -3;
        } else if (i >= candidate.data_offset &&
                   i < candidate.data_offset + candidate.data_length) {
            if (write_byte(memory_context, DMEM_BASE + i - candidate.data_offset, byte)) return -3;
        } else if (byte) {
            return -1;
        }
    }
    if ((~crc) != candidate.payload_crc) return -1;
    for (i = candidate.instruction_length; i < candidate.instruction_size; ++i)
        if (write_byte(memory_context, IMEM_BASE + i, 0)) return -3;
    for (i = candidate.data_length; i < candidate.data_size; ++i)
        if (write_byte(memory_context, DMEM_BASE + i, 0)) return -3;
    *image = candidate;
    return 0;
}

int dh_load_preferred(dh_flash_read_byte read_byte, void *flash_context,
                      dh_memory_write_byte write_byte, void *memory_context,
                      uint32_t flash_size, struct dh_image *image)
{
    static const uint32_t slots[3] = {0x10000u, 0x20000u, 0x30000u};
    int saw_io_error = 0;
    unsigned i;
    if (!image || !write_byte) return -1;
    for (i = 0; i < 3; ++i) {
        int status = dh_load_slot(read_byte, flash_context, write_byte, memory_context,
                                  flash_size, slots[i], image);
        if (!status || status == -3) return status;
        if (status == -2) saw_io_error = 1;
    }
    return saw_io_error ? -2 : -1;
}
