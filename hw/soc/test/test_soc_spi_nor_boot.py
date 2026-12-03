"""Boot image format rejection and SRAM write-error boundary checks."""
# SPI model serves MCU2 bytes -> DUT validates header -> bank write channel.
# Bad magic/version/reserved fields must error before writes; a stalled first
# write must hold address/data, and injected write failure must stop boot.

import zlib

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, First, RisingEdge, Timer, with_timeout

BOOT_MAGIC = b"MCU2"
BOOT_IMAGE_BYTES = 4128
BOOT_ERROR_HEADER = 1
BOOT_ERROR_MEMORY_WRITE = 2


def valid_image():
    segments = (bytes(1024),) * 4
    header = bytearray(32)
    header[:4] = BOOT_MAGIC
    header[4] = 1
    for index, segment in enumerate(segments):
        header[8 + 4 * index : 12 + 4 * index] = zlib.crc32(segment).to_bytes(
            4, "little"
        )
    header[24:28] = zlib.crc32(header[:24]).to_bytes(4, "little")
    image = bytes(header) + b"".join(segments)
    assert len(image) == BOOT_IMAGE_BYTES
    return image


def malformed_format_image(field):
    image = bytearray(valid_image())
    if field == "magic":
        image[0] ^= 1
    elif field == "version":
        image[4] = 2
    elif field == "reserved_header":
        image[5] = 1
    elif field == "reserved_tail":
        image[28] = 1
    else:
        raise ValueError(f"unknown malformed header field: {field}")
    image[24:28] = zlib.crc32(image[:24]).to_bytes(4, "little")
    return bytes(image)


async def spi_nor_model(dut, image_ref):
    dut.flash_miso_i.value = 0
    while True:
        await FallingEdge(dut.flash_cs_n_o)
        bit_count = 0
        dut.flash_miso_i.value = 0
        while int(dut.flash_cs_n_o.value) == 0:
            await First(
                RisingEdge(dut.flash_sclk_o),
                RisingEdge(dut.flash_cs_n_o),
            )
            if int(dut.flash_cs_n_o.value) != 0:
                break
            await Timer(1, unit="ns")
            bit_count += 1
            image_bit = bit_count - 32
            image = image_ref[0]
            if 0 <= image_bit < len(image) * 8:
                byte = image[image_bit // 8]
                bit = (byte >> (7 - image_bit % 8)) & 1
            else:
                bit = 1
            dut.flash_miso_i.value = bit


async def reset_dut(dut):
    dut.rst_n_i.value = 0
    dut.mem_write_ready_i.value = 0
    dut.mem_write_done_i.value = 0
    dut.mem_write_error_i.value = 0
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    dut.rst_n_i.value = 1


@cocotb.test()
async def rejects_bad_magic_version_and_reserved_header_fields(dut):
    cocotb.start_soon(Clock(dut.clk_i, 25, unit="ns").start())
    dut.flash_miso_i.value = 0
    image_ref = [valid_image()]
    cocotb.start_soon(spi_nor_model(dut, image_ref))

    for field in ("magic", "version", "reserved_header", "reserved_tail"):
        image_ref[0] = malformed_format_image(field)
        await reset_dut(dut)
        await with_timeout(
            RisingEdge(dut.boot_error_o), 1, timeout_unit="ms"
        )
        assert int(dut.boot_done_o.value) == 0
        assert int(dut.boot_error_code_o.value) == BOOT_ERROR_HEADER, field
        assert int(dut.mem_write_valid_o.value) == 0, field
        for _ in range(8):
            await RisingEdge(dut.clk_i)
            assert int(dut.mem_write_valid_o.value) == 0, field


async def fail_first_memory_write(dut):
    for _ in range(100000):
        await FallingEdge(dut.clk_i)
        valid = int(dut.mem_write_valid_o.value)
        if valid:
            assert valid == 1, f"unexpected simultaneous boot writes: {valid:04b}"
            address = int(dut.mem_write_address_flat_o.value) & 0x3FF
            data = int(dut.mem_write_data_flat_o.value) & 0xFFFFFFFF

            # The boot loader must hold the selected write stable while SRAM
            # backpressure withholds ready.
            for _ in range(5):
                await RisingEdge(dut.clk_i)
                await Timer(1, unit="ns")
                assert int(dut.mem_write_valid_o.value) == valid
                assert int(dut.mem_write_address_flat_o.value) & 0x3FF == address
                assert int(dut.mem_write_data_flat_o.value) & 0xFFFFFFFF == data

            await FallingEdge(dut.clk_i)
            dut.mem_write_ready_i.value = valid
            await RisingEdge(dut.clk_i)
            await Timer(1, unit="ns")
            dut.mem_write_ready_i.value = 0
            for _ in range(2):
                await RisingEdge(dut.clk_i)
            dut.mem_write_done_i.value = valid
            dut.mem_write_error_i.value = valid
            await RisingEdge(dut.clk_i)
            await Timer(1, unit="ns")
            dut.mem_write_done_i.value = 0
            dut.mem_write_error_i.value = 0
            return address, data
    raise AssertionError("boot loader did not issue an SRAM write")


@cocotb.test()
async def reports_first_sram_write_error_without_advancing_boot(dut):
    cocotb.start_soon(Clock(dut.clk_i, 25, unit="ns").start())
    dut.flash_miso_i.value = 0
    image_ref = [valid_image()]
    cocotb.start_soon(spi_nor_model(dut, image_ref))
    await reset_dut(dut)

    fault_task = cocotb.start_soon(fail_first_memory_write(dut))
    await with_timeout(
        RisingEdge(dut.boot_error_o), 5, timeout_unit="ms"
    )
    address, data = await fault_task
    assert address == 0
    assert data == 0
    assert int(dut.boot_done_o.value) == 0
    assert int(dut.boot_error_code_o.value) == BOOT_ERROR_MEMORY_WRITE
    assert int(dut.mem_write_valid_o.value) == 0
