/* Host-side fixed-vector and fault tests; does not execute the MCU ROM. */
#include "image_reader.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static unsigned char flash[0x40000];
static unsigned char ram[0x8000];
static int fail_slot = -1;
static int fail_write;
static unsigned corrupt_after;
static unsigned reads;
static const uint32_t vector[16] = {
    0x314d4844u, 1, 64, 0, 0x20000000u, 4, 8, 4, 8, 64, 68, 72,
    0x193fb16fu, 0xc7e61ea2u, 0, 0
};
static const unsigned char payload[8] = {0x13, 0, 0, 0, 0x78, 0x56, 0x34, 0x12};

static int read_byte(void *context, uint32_t address, uint8_t *value)
{
    (void)context;
    assert(address < sizeof flash);
    ++reads;
    if (fail_slot == 0 || (fail_slot > 0 && address / 0x10000u == (unsigned)fail_slot))
        return -1;
    *value = flash[address];
    if (corrupt_after && reads > corrupt_after && address == 0x10040u)
        *value ^= 1;
    return 0;
}

static int write_byte(void *context, uint32_t address, uint8_t value)
{
    (void)context;
    assert(address >= 0x20000000u && address < 0x20008000u);
    if (fail_write) return -1;
    ram[address - 0x20000000u] = value;
    return 0;
}

static void put32(uint32_t address, uint32_t value)
{
    unsigned i;
    for (i = 0; i < 4; ++i) flash[address + i] = (unsigned char)(value >> (8u*i));
}

static uint32_t reference_crc(uint32_t address, unsigned length)
{
    uint32_t crc = 0xffffffffu;
    unsigned i, b;
    for (i = 0; i < length; ++i) {
        crc ^= flash[address+i];
        for (b = 0; b < 8; ++b)
            crc = (crc & 1u) ? (crc >> 1) ^ 0xedb88320u : crc >> 1;
    }
    return ~crc;
}

static void write_vector(uint32_t slot)
{
    unsigned i;
    for (i = 0; i < 16; ++i) put32(slot + 4*i, vector[i]);
    memcpy(flash + slot + 64, payload, sizeof payload);
}

static void fix_header_crc(uint32_t slot)
{
    put32(slot + 52, 0);
    put32(slot + 52, reference_crc(slot, 64));
}

int main(void)
{
    struct dh_image image;
    const uint32_t a = 0x10000, b = 0x20000, g = 0x30000;
    memset(flash, 0xff, sizeof flash);
    write_vector(a); write_vector(b); write_vector(g);
    assert(reference_crc(a, 52) != 0xc7e61ea2u); /* CRC covers all 64 bytes */
    assert(dh_select_image(read_byte, 0, sizeof flash, &image) == 0 && image.slot == a);
    assert(image.entry == 0x20000000u && image.instruction_size == 8 &&
           image.data_offset == 68 && image.data_length == 4 && image.total_length == 72);
    flash[a+64] ^= 1;
    assert(dh_select_image(read_byte, 0, sizeof flash, &image) == 0 && image.slot == b);
    flash[b] ^= 1;
    assert(dh_select_image(read_byte, 0, sizeof flash, &image) == 0 && image.slot == g);
    flash[g+70] ^= 1;
    image.slot = 0xabcdef01u;
    assert(dh_select_image(read_byte, 0, sizeof flash, &image) == -1 && image.slot == 0xabcdef01u);
    write_vector(a); write_vector(b); write_vector(g);
    fail_slot = 1;
    assert(dh_select_image(read_byte, 0, sizeof flash, &image) == 0 && image.slot == b);
    fail_slot = 0; image.slot = 0xabcdef01u;
    assert(dh_select_image(read_byte, 0, sizeof flash, &image) == -2 && image.slot == 0xabcdef01u);
    fail_slot = -1;
    assert(dh_validate_slot(read_byte, 0, 0x3ffff, a, &image) == -1);
    assert(dh_validate_slot(read_byte, 0, sizeof flash, 0xffffff00u, &image) == -1);
    put32(a+24, 16385); fix_header_crc(a);
    assert(dh_validate_slot(read_byte, 0, sizeof flash, a, &image) == -1);
    write_vector(a); put32(a+16, 0x20000003u); fix_header_crc(a);
    assert(dh_validate_slot(read_byte, 0, sizeof flash, a, &image) == -1);
    write_vector(a); put32(a+40, 0xfffffffcu); fix_header_crc(a);
    assert(dh_validate_slot(read_byte, 0, sizeof flash, a, &image) == -1);
    write_vector(a); put32(a+20, 3); flash[a+67] = 0x55;
    put32(a+48, reference_crc(a+64, 8)); fix_header_crc(a);
    assert(dh_validate_slot(read_byte, 0, sizeof flash, a, &image) == -1);
    write_vector(a); memset(ram, 0xa5, sizeof ram);
    assert(dh_load_slot(read_byte, 0, write_byte, 0, sizeof flash, a, &image) == 0);
    assert(!memcmp(ram, payload, 4) && !memcmp(ram+0x4000, payload+4, 4));
    for (unsigned i = 4; i < 8; ++i) assert(!ram[i] && !ram[0x4000+i]);
    assert(ram[8] == 0xa5 && ram[0x1008] == 0xa5);
    reads = 0; corrupt_after = 72; image.slot = 0xabcdef01u;
    assert(dh_load_slot(read_byte, 0, write_byte, 0, sizeof flash, a, &image) == -1 &&
           image.slot == 0xabcdef01u);
    reads = 0;
    assert(dh_load_preferred(read_byte, 0, write_byte, 0, sizeof flash, &image) == 0 &&
           image.slot == b);
    corrupt_after = 0; fail_write = 1;
    assert(dh_load_slot(read_byte, 0, write_byte, 0, sizeof flash, a, &image) == -3);
    assert(dh_load_preferred(read_byte, 0, write_byte, 0, sizeof flash, &image) == -3);
    printf("PASS image reader fixed CRC vector, bounds, fallback, transport and padding (%u reads)\n", reads);
    return 0;
}
