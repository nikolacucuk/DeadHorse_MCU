/* Bounded version-1 flash-image reader for the integer ASIC boot ROM.
 * The caller supplies transport and owns recovery, write authorization and
 * the eventual fence.i/jump. Validation alone never releases application code.
 */
#ifndef DEADHORSE_ASIC_IMAGE_READER_H
#define DEADHORSE_ASIC_IMAGE_READER_H

#include <stdint.h>

typedef int (*dh_flash_read_byte)(void *context, uint32_t address, uint8_t *value);
typedef int (*dh_memory_write_byte)(void *context, uint32_t address, uint8_t value);

struct dh_image {
    uint32_t slot, entry;
    uint32_t instruction_offset, instruction_length, instruction_size;
    uint32_t data_offset, data_length, data_size;
    uint32_t total_length, payload_crc;
};

/* 0: valid; -1: invalid image/capacity; -2: transport failed.
 * No destination is modified. CRC detects corruption, not authenticity.
 */
int dh_validate_slot(dh_flash_read_byte read_byte, void *context,
                     uint32_t flash_size, uint32_t slot, struct dh_image *image);

/* Try the first-flash A, B and golden slots in that order. The selected image
 * is published only on success. All-invalid and all-I/O-error return nonzero.
 */
int dh_select_image(dh_flash_read_byte read_byte, void *context,
                    uint32_t flash_size, struct dh_image *image);

/* Validate, copy and zero-fill; recheck CRC over the bytes actually copied.
 * The caller must keep application execution stopped and authorize IMEM
 * writes, then use fence.i before jumping. A failure can leave partial data.
 * 0: valid; -1: invalid; -2: transport failed; -3: memory write failed.
 */
int dh_load_slot(dh_flash_read_byte read_byte, void *flash_context,
                 dh_memory_write_byte write_byte, void *memory_context,
                 uint32_t flash_size, uint32_t slot, struct dh_image *image);

/* Try A, B and golden, including transport/CRC failure during loading.
 * A memory-write error stops immediately; it is not a flash-slot failure.
 */
int dh_load_preferred(dh_flash_read_byte read_byte, void *flash_context,
                      dh_memory_write_byte write_byte, void *memory_context,
                      uint32_t flash_size, struct dh_image *image);

#endif
