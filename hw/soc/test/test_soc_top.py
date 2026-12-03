"""Boot and exercise both real generated cores through the connected SoC."""
# Integrated scenarios: malformed CRC / reset-abort -> no execution; valid
# image -> four SRAM banks -> both real cores -> mailbox responses. Separate
# tests route UART/QSPI MMIO and optional packed firmware through the same top.

import os
import json
from pathlib import Path
import zlib

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, First, RisingEdge, Timer, with_timeout

SYS_PERIOD_NS = 25
BOOT_MAGIC = b"MCU2"
MAILBOX_BASE = 0x40003000
QSPI_BASE = 0x40000000
UART_BASE = 0x40001000
BOOT_ERROR_HEADER_CRC = 1
BOOT_ERROR_SEGMENT_CRC = 3


def encode_lui(rd, immediate20):
    return ((immediate20 & 0xFFFFF) << 12) | (rd << 7) | 0x37


def encode_addi(rd, rs1, immediate12):
    return (
        ((immediate12 & 0xFFF) << 20)
        | (rs1 << 15)
        | (rd << 7)
        | 0x13
    )


def encode_sw(rs2, rs1, immediate12):
    immediate = immediate12 & 0xFFF
    return (
        (((immediate >> 5) & 0x7F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (2 << 12)
        | ((immediate & 0x1F) << 7)
        | 0x23
    )


def encode_lw(rd, rs1, immediate12):
    return (
        ((immediate12 & 0xFFF) << 20)
        | (rs1 << 15)
        | (2 << 12)
        | (rd << 7)
        | 0x03
    )


def encode_andi(rd, rs1, immediate12):
    return (
        ((immediate12 & 0xFFF) << 20)
        | (rs1 << 15)
        | (7 << 12)
        | (rd << 7)
        | 0x13
    )


def encode_bne(rs1, rs2, offset):
    immediate = offset & 0x1FFF
    return (
        (((immediate >> 12) & 1) << 31)
        | (((immediate >> 5) & 0x3F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (1 << 12)
        | (((immediate >> 1) & 0xF) << 8)
        | (((immediate >> 11) & 1) << 7)
        | 0x63
    )


def make_mmio_rx_to_mailbox_program(base, tx_word, mailbox_offset):
    upper = ((tx_word + 0x800) >> 12) & 0xFFFFF
    lower = tx_word & 0xFFF
    if lower >= 0x800:
        lower -= 0x1000
    instructions = (
        encode_lui(1, base >> 12),
        encode_lui(2, upper),
        encode_addi(2, 2, lower),
        encode_sw(2, 1, 8),
        encode_lw(3, 1, 0),          # poll RX-empty status bit 0
        encode_andi(4, 3, 1),
        encode_bne(4, 0, -8),       # retry while RX FIFO is empty
        encode_lw(3, 1, 4),          # consume one received word
        encode_lui(5, MAILBOX_BASE >> 12),
        encode_sw(3, 5, mailbox_offset),
        0x0000006F,                  # park after publishing the received word
    )
    image = bytearray(1024)
    for index, instruction in enumerate(instructions):
        image[index * 4 : index * 4 + 4] = instruction.to_bytes(4, "little")
    return bytes(image)


def record_uart_coverage(test_name, bins):
    """Optionally emit UART package witnesses after integrated assertions pass."""
    filename = os.getenv("UART_COVERAGE_FILE")
    if not filename:
        return
    path = Path(filename)
    path.parent.mkdir(parents=True, exist_ok=True)
    observed = json.loads(path.read_text()) if path.exists() else {}
    observed[test_name] = sorted(set(observed.get(test_name, [])) | set(bins))
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(observed, sort_keys=True) + "\n")
    temporary.replace(path)


def firmware(mailbox_offset, value):
    image = bytearray(1024)
    instructions = (
        encode_lui(1, MAILBOX_BASE >> 12),
        encode_lui(2, value >> 12),
        encode_addi(2, 2, value & 0xFFF),
        encode_sw(2, 1, mailbox_offset),
        encode_addi(2, 0, 0x111),
        encode_sw(2, 1, mailbox_offset),  # full-slot response must be an error
        0x0000006F,  # jal x0, 0: stay in the test program after the store
    )
    for index, instruction in enumerate(instructions):
        image[index * 4 : index * 4 + 4] = instruction.to_bytes(4, "little")
    return bytes(image)


def make_boot_image(
    corrupt_segment_crc=False,
    corrupt_header_crc=False,
    clocked_value=0x51A7,
    four_phase_value=0x62B8,
):
    segments = (
        firmware(4, clocked_value),
        bytes(1024),
        firmware(8, four_phase_value),
        bytes(1024),
    )
    header = bytearray(32)
    header[0:4] = BOOT_MAGIC
    header[4] = 1
    for index, segment in enumerate(segments):
        crc = zlib.crc32(segment)
        if corrupt_segment_crc and index == 0:
            crc ^= 1
        header[8 + 4 * index : 12 + 4 * index] = crc.to_bytes(4, "little")
    header[24:28] = zlib.crc32(header[:24]).to_bytes(4, "little")
    if corrupt_header_crc:
        header[24] ^= 1
    return bytes(header) + b"".join(segments)


def make_mmio_peripheral_boot_image():
    segments = (
        make_mmio_rx_to_mailbox_program(UART_BASE, 0x12345678, 4),
        bytes(1024),
        make_mmio_rx_to_mailbox_program(QSPI_BASE, 0xA1B2C3D4, 8),
        bytes(1024),
    )
    header = bytearray(32)
    header[:4] = BOOT_MAGIC
    header[4] = 1
    for index, segment in enumerate(segments):
        header[8 + 4 * index : 12 + 4 * index] = zlib.crc32(segment).to_bytes(
            4, "little"
        )
    header[24:28] = zlib.crc32(header[:24]).to_bytes(4, "little")
    return bytes(header) + b"".join(segments)


async def spi_nor_model(dut, image_ref):
    """Serve the continuous 0x03/24-bit-address read on MISO."""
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
                bit = (byte >> (7 - (image_bit % 8))) & 1
            else:
                bit = 1
            dut.flash_miso_i.value = bit


async def observe_core_transactions(dut, events):
    while True:
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        boot_write_done = int(dut.boot_write_done_o.value)
        new_boot_write_done = boot_write_done & ~events["last_boot_write_done"]
        for bank in range(4):
            if (new_boot_write_done >> bank) & 1:
                events["boot_write_commits"][bank] += 1
        events["last_boot_write_done"] = boot_write_done

        for core in range(2):
            valid = (int(dut.core_req_valid_o.value) >> core) & 1
            ready = (int(dut.core_req_ready_o.value) >> core) & 1
            if valid and ready:
                operation = (
                    int(dut.clocked_req_operation_o.value)
                    if core == 0
                    else int(dut.four_phase_req_operation_o.value)
                )
                address = (
                    int(dut.clocked_req_address_o.value)
                    if core == 0
                    else int(dut.four_phase_req_address_o.value)
                )
                events["requests"][core].append((operation, address))
                request_data = (
                    int(dut.clocked_req_data_o.value)
                    if core == 0
                    else int(dut.four_phase_req_data_o.value)
                )
                events["request_details"][core].append(
                    (operation, address, request_data)
                )

            rsp_valid = (int(dut.core_rsp_valid_o.value) >> core) & 1
            rsp_ready = (int(dut.core_rsp_ready_o.value) >> core) & 1
            if rsp_valid and rsp_ready:
                events["responses"][core] += 1
                if (int(dut.core_rsp_error_o.value) >> core) & 1:
                    events["response_errors"][core] += 1


async def reset_dut(dut):
    dut.rst_n_i.value = 0
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    dut.rst_n_i.value = 1


def boot_write_counts(events):
    return list(events["boot_write_commits"])


async def wait_for_boot_write_count(dut, events, bank, count):
    for _ in range(50000):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if events["boot_write_commits"][bank] >= count:
            return
    raise AssertionError(
        f"boot write count for bank {bank} did not reach {count}; "
        f"counts={events['boot_write_commits']}"
    )


@cocotb.test()
async def boots_crc_checks_reset_and_runs_both_cores_through_mesh(dut):
    clock = Clock(dut.clk_i, SYS_PERIOD_NS, unit="ns")
    cocotb.start_soon(clock.start())
    dut.rst_n_i.value = 0
    dut.input_pad_i.value = 0
    dut.bidir_pad_i.value = 0
    dut.flash_miso_i.value = 0

    events = {
        "requests": [[], []],
        "request_details": [[], []],
        "responses": [0, 0],
        "response_errors": [0, 0],
        "boot_write_commits": [0, 0, 0, 0],
        "last_boot_write_done": 0,
    }
    image_ref = [make_boot_image(corrupt_segment_crc=True)]
    cocotb.start_soon(spi_nor_model(dut, image_ref))
    cocotb.start_soon(observe_core_transactions(dut, events))

    # A valid header with a deliberately incorrect IMEM0 CRC must fail only
    # after that complete segment has arrived; neither core may leave reset.
    await reset_dut(dut)
    await with_timeout(
        RisingEdge(dut.boot_error_o), 5, timeout_unit="ms"
    )
    assert int(dut.boot_done_o.value) == 0
    assert int(dut.boot_error_code_o.value) == BOOT_ERROR_SEGMENT_CRC
    assert events["requests"] == [[], []]
    assert int(dut.boot_write_valid_o.value) == 0
    assert int(dut.mailbox0_full_o.value) == 0
    assert int(dut.mailbox1_full_o.value) == 0

    # All segment CRCs are correct, but the independent header CRC is bad.
    # Header validation must reject the image before any new SRAM write.
    image_ref[0] = make_boot_image(corrupt_header_crc=True)
    header = image_ref[0][:32]
    for index in range(4):
        segment = image_ref[0][32 + index * 1024 : 32 + (index + 1) * 1024]
        assert int.from_bytes(header[8 + 4 * index : 12 + 4 * index], "little") == (
            zlib.crc32(segment)
        )
    assert int.from_bytes(header[24:28], "little") != zlib.crc32(header[:24])
    writes_before_bad_header = boot_write_counts(events)
    await reset_dut(dut)
    await with_timeout(RisingEdge(dut.boot_error_o), 5, timeout_unit="ms")
    assert int(dut.boot_done_o.value) == 0
    assert int(dut.boot_error_code_o.value) == BOOT_ERROR_HEADER_CRC
    assert boot_write_counts(events) == writes_before_bad_header
    assert int(dut.boot_write_valid_o.value) == 0
    assert events["requests"] == [[], []]

    # Start a distinct valid image and abort it after several writes while
    # SPI is still active. Reset must discard this in-flight transaction.
    image_ref[0] = make_boot_image(clocked_value=0xD00D, four_phase_value=0xBEEF)
    await reset_dut(dut)
    abort_start_counts = boot_write_counts(events)
    await wait_for_boot_write_count(
        dut, events, 0, abort_start_counts[0] + 4
    )
    await with_timeout(RisingEdge(dut.flash_sclk_o), 1, timeout_unit="us")
    await Timer(1, unit="ns")
    assert int(dut.flash_cs_n_o.value) == 0, "SPI transfer was not active at abort"
    assert int(dut.boot_done_o.value) == 0
    assert int(dut.boot_error_o.value) == 0
    assert events["requests"] == [[], []]

    writes_at_abort = boot_write_counts(events)
    requests_at_abort = [len(requests) for requests in events["requests"]]
    dut.rst_n_i.value = 0
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.boot_done_o.value) == 0
    assert int(dut.boot_error_o.value) == 0
    assert int(dut.boot_write_valid_o.value) == 0
    assert int(dut.boot_write_done_o.value) == 0
    assert boot_write_counts(events) == writes_at_abort
    assert [len(requests) for requests in events["requests"]] == requests_at_abort
    assert int(dut.mailbox0_full_o.value) == 0
    assert int(dut.mailbox1_full_o.value) == 0

    # Retry from byte zero with the intended firmware. Check that no stale
    # completion, write, or request leaks through reset before loading starts.
    image_ref[0] = make_boot_image()
    retry_start_counts = boot_write_counts(events)
    dut.rst_n_i.value = 1
    for _ in range(100):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.boot_done_o.value) == 0
        assert int(dut.boot_error_o.value) == 0
        assert int(dut.boot_write_valid_o.value) == 0
        assert int(dut.boot_write_done_o.value) == 0
        assert boot_write_counts(events) == retry_start_counts
        assert [len(requests) for requests in events["requests"]] == requests_at_abort

    await with_timeout(
        First(RisingEdge(dut.boot_done_o), RisingEdge(dut.boot_error_o)),
        12,
        timeout_unit="ms",
    )
    assert int(dut.boot_done_o.value) == 1, (
        f"valid image boot failed with error code "
        f"{int(dut.boot_error_code_o.value)}"
    )
    assert int(dut.boot_error_o.value) == 0
    retry_write_delta = [
        after - before
        for after, before in zip(boot_write_counts(events), retry_start_counts)
    ]
    assert retry_write_delta == [256, 256, 256, 256], (
        "reset retry must commit exactly one complete image without stale "
        f"writes; per-bank delta={retry_write_delta}"
    )

    for _ in range(50000):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.mailbox0_full_o.value) and int(dut.mailbox1_full_o.value):
            break
    assert int(dut.mailbox0_full_o.value) == 1, "ClockedCore mailbox write missing"
    assert int(dut.mailbox0_data_o.value) == 0x51A7
    assert int(dut.mailbox1_full_o.value) == 1, (
        "FourPhaseCore mailbox write missing; "
        f"requests={events['requests'][1]}, responses={events['responses'][1]}, "
        f"response_errors={events['response_errors'][1]}, "
        f"native_req={int(dut.four_phase_native_request_req_o.value)}/"
        f"{int(dut.four_phase_native_request_ack_o.value)}, "
        f"native_rsp={int(dut.four_phase_native_response_req_o.value)}/"
        f"{int(dut.four_phase_native_response_ack_o.value)}, "
        f"bridge_state={int(dut.four_phase_bridge_state_o.value)}, "
        f"trace_pc=0x{int(dut.four_phase_trace_pc_o.value):08x}, "
        f"trace_valid={int(dut.four_phase_trace_valid_o.value)}, "
        f"trace_instruction=0x{int(dut.four_phase_trace_instruction_o.value):08x}"
    )
    assert int(dut.mailbox1_data_o.value) == 0x62B8

    for _ in range(50000):
        if all(count > 0 for count in events["response_errors"]):
            break
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")

    for core, mailbox_address, expected_value in (
        (0, MAILBOX_BASE + 4, 0x51A7),
        (1, MAILBOX_BASE + 8, 0x62B8),
    ):
        requests = events["requests"][core]
        assert any(address < 1024 for _, address in requests), (
            f"core {core} did not fetch instructions through the mesh"
        )
        assert any(
            operation == 2 and address == mailbox_address
            for operation, address in requests
        ), f"core {core} did not issue its mailbox store"
        assert events["responses"][core] > 0, (
            f"core {core} did not accept a routed memory/MMIO response"
        )
        assert events["response_errors"][core] == 1, (
            f"core {core} did not receive exactly one expected full-slot error"
        )


async def receive_peripheral_uart_word(dut):
    uart_tx = dut.peripheral_uart_tx_o
    decoded = bytearray()
    for byte_index in range(4):
        await with_timeout(FallingEdge(uart_tx), 100, timeout_unit="us")
        await Timer(750, unit="ns")
        value = 0
        for bit in range(8):
            value |= int(uart_tx.value) << bit
            await Timer(500, unit="ns")
        assert int(uart_tx.value) == 1, (
            f"peripheral UART stop bit low at byte {byte_index}"
        )
        decoded.append(value)
    return int.from_bytes(decoded, "big")


async def send_peripheral_uart_bytes(dut, data):
    bit_time_ns = 500
    input_value = int(dut.input_pad_i.value)
    for byte in data:
        input_value &= ~(1 << 3)
        dut.input_pad_i.value = input_value
        await Timer(bit_time_ns, unit="ns")
        for bit in range(8):
            input_value = (input_value & ~(1 << 3)) | (((byte >> bit) & 1) << 3)
            dut.input_pad_i.value = input_value
            await Timer(bit_time_ns, unit="ns")
        input_value |= 1 << 3
        dut.input_pad_i.value = input_value
        await Timer(bit_time_ns, unit="ns")


def set_input_pad_bit(dut, index, value):
    pads = int(dut.input_pad_i.value)
    mask = 1 << index
    dut.input_pad_i.value = (pads & ~mask) | ((value & 1) << index)


def set_qspi_input_nibble(dut, nibble):
    pads = int(dut.bidir_pad_i.value)
    pads = (pads & ~(0xF << 2)) | ((nibble & 0xF) << 2)
    dut.bidir_pad_i.value = pads


async def qspi_full_duplex_word(dut, rx_word, select=True, deselect=True):
    set_input_pad_bit(dut, 4, 0)
    if select:
        set_input_pad_bit(dut, 5, 0)
        await Timer(400, unit="ns")
    tx_nibbles = []
    for shift in range(28, -1, -4):
        set_qspi_input_nibble(dut, rx_word >> shift)
        await Timer(250, unit="ns")
        output_enable = (int(dut.bidir_pad_oe_o.value) >> 2) & 0xF
        assert output_enable == 0xF, (
            f"QSPI TX did not enable all four data lines: OE={output_enable:x}, "
            f"CS_n={(int(dut.input_pad_i.value) >> 5) & 1}, "
            f"SCLK={(int(dut.input_pad_i.value) >> 4) & 1}, "
            f"stream_valid={int(dut.qspi_stream_valid_o.value)}, "
            f"stream_ready={int(dut.qspi_stream_ready_o.value)}, "
            f"stream_data=0x{int(dut.qspi_stream_data_o.value):08x}, "
            f"fifo_count={int(dut.qspi_tx_fifo_count_o.value)}"
        )
        tx_nibbles.append((int(dut.bidir_pad_o.value) >> 2) & 0xF)
        set_input_pad_bit(dut, 4, 1)
        await Timer(250, unit="ns")
        set_input_pad_bit(dut, 4, 0)
        await Timer(250, unit="ns")

    if deselect:
        set_input_pad_bit(dut, 5, 1)
        await Timer(400, unit="ns")
        assert ((int(dut.bidir_pad_oe_o.value) >> 2) & 0xF) == 0
    tx_word = 0
    for nibble in tx_nibbles:
        tx_word = (tx_word << 4) | nibble
    return tx_word


@cocotb.test()
async def actual_uart_and_qspi_peripherals_roundtrip_through_mmio(dut):
    cocotb.start_soon(Clock(dut.clk_i, SYS_PERIOD_NS, unit="ns").start())
    dut.rst_n_i.value = 0
    dut.input_pad_i.value = (1 << 2) | (1 << 3) | (1 << 5)
    dut.bidir_pad_i.value = 0
    dut.flash_miso_i.value = 0

    events = {
        "requests": [[], []],
        "request_details": [[], []],
        "responses": [0, 0],
        "response_errors": [0, 0],
        "boot_write_commits": [0, 0, 0, 0],
        "last_boot_write_done": 0,
    }
    image = make_mmio_peripheral_boot_image()
    image_ref = [image]
    cocotb.start_soon(spi_nor_model(dut, image_ref))
    cocotb.start_soon(observe_core_transactions(dut, events))

    await reset_dut(dut)
    await with_timeout(
        First(RisingEdge(dut.boot_done_o), RisingEdge(dut.boot_error_o)),
        12,
        timeout_unit="ms",
    )
    assert int(dut.boot_done_o.value) == 1, (
        f"peripheral test image boot failed with error "
        f"{int(dut.boot_error_code_o.value)}"
    )
    assert events["boot_write_commits"] == [256, 256, 256, 256]

    uart_tx_task = cocotb.start_soon(receive_peripheral_uart_word(dut))
    qspi_tx_word = 0xA1B2C3D4
    for _ in range(100000):
        if any(
            operation == 2 and address == QSPI_BASE + 8 and data == qspi_tx_word
            for operation, address, data in events["request_details"][1]
        ):
            break
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
    else:
        raise AssertionError(
            "FourPhaseCore did not issue QSPI TX MMIO write; "
            f"requests={events['request_details'][1]}"
        )

    # Allow the QSPI MMIO request to reach its FIFO, then exchange one
    # simultaneous 32-bit quad-SPI TX/RX word over the actual top-level pads.
    await Timer(1000, unit="ns")
    assert int(dut.qspi_stream_valid_o.value) == 1, (
        "QSPI MMIO TX did not reach peripheral stream: "
        f"fifo_count={int(dut.qspi_tx_fifo_count_o.value)}, "
        f"stream_data=0x{int(dut.qspi_stream_data_o.value):08x}, "
        f"ready={int(dut.qspi_stream_ready_o.value)}"
    )
    qspi_rx_word = 0x12345678
    observed_qspi_tx = await qspi_full_duplex_word(dut, qspi_rx_word)
    assert observed_qspi_tx == qspi_tx_word, (
        f"QSPI TX mismatch: got 0x{observed_qspi_tx:08x}, "
        f"expected 0x{qspi_tx_word:08x}"
    )

    observed_uart_tx = await uart_tx_task
    assert observed_uart_tx == 0x12345678, (
        f"peripheral UART TX word 0x{observed_uart_tx:08x} did not match MMIO"
    )
    uart_rx_word = 0xDEADBEEF
    await send_peripheral_uart_bytes(dut, uart_rx_word.to_bytes(4, "big"))

    for _ in range(100000):
        if int(dut.mailbox0_full_o.value) and int(dut.mailbox1_full_o.value):
            break
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
    assert int(dut.mailbox0_full_o.value) == 1, (
        "peripheral UART RX word did not reach ClockedCore mailbox via MMIO"
    )
    assert int(dut.mailbox0_data_o.value) == uart_rx_word
    assert int(dut.mailbox1_full_o.value) == 1, (
        "QSPI RX word did not reach FourPhaseCore mailbox via MMIO"
    )
    assert int(dut.mailbox1_data_o.value) == qspi_rx_word
    record_uart_coverage(
        "actual_uart_and_qspi_peripherals_roundtrip_through_mmio",
        [
            "US01.tx-write-to-physical-uart",
            "US02.rx-word-status-pop-order",
        ],
    )


def load_supplied_firmware_image():
    image_path = Path(os.environ["SOC_FIRMWARE_IMAGE"])
    if not image_path.is_absolute():
        image_path = Path(__file__).resolve().parents[3] / image_path
    image = image_path.read_bytes()
    assert len(image) == 4128, (
        f"SOC_FIRMWARE_IMAGE must be exactly 4128 bytes, got {len(image)} "
        f"from {image_path}"
    )
    header = image[:32]
    assert header[:4] == BOOT_MAGIC, f"invalid MCU2 magic in {image_path}"
    assert header[4] == 1, f"unsupported MCU2 version {header[4]}"
    assert header[5:8] == bytes(3) and header[28:32] == bytes(4), (
        "MCU2 reserved header bytes must be zero"
    )
    assert int.from_bytes(header[24:28], "little") == zlib.crc32(header[:24]), (
        "MCU2 header CRC mismatch"
    )
    for index in range(4):
        segment = image[32 + index * 1024 : 32 + (index + 1) * 1024]
        expected = int.from_bytes(header[8 + 4 * index : 12 + 4 * index], "little")
        assert zlib.crc32(segment) == expected, (
            f"MCU2 segment {index} CRC mismatch"
        )
    return image, image_path


def host_crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (
                ((crc << 1) ^ 0x1021) & 0xFFFF
                if crc & 0x8000
                else (crc << 1) & 0xFFFF
            )
    return crc


def make_host_read_frame(destination, tag, address):
    frame = bytearray((0xA5, 0x5A, 0x01, destination, tag))
    frame.extend(address.to_bytes(4, "little"))
    frame.extend(bytes(4))
    frame.append(0xF)
    crc = host_crc16(frame)
    frame.extend(crc.to_bytes(2, "little"))
    assert len(frame) == 16
    return bytes(frame)


async def send_host_uart_frame(dut, frame):
    bit_time_ns = 500
    input_value = int(dut.input_pad_i.value)
    for byte in frame:
        input_value &= ~(1 << 2)
        dut.input_pad_i.value = input_value
        await Timer(bit_time_ns, unit="ns")
        for bit in range(8):
            input_value = (input_value & ~(1 << 2)) | (((byte >> bit) & 1) << 2)
            dut.input_pad_i.value = input_value
            await Timer(bit_time_ns, unit="ns")
        input_value |= 1 << 2
        dut.input_pad_i.value = input_value
        await Timer(bit_time_ns, unit="ns")


async def receive_host_uart_frame(dut):
    uart_tx = dut.host_uart_tx_o
    frame = bytearray()
    for byte_index in range(16):
        await with_timeout(FallingEdge(uart_tx), 100, timeout_unit="us")
        await Timer(750, unit="ns")
        value = 0
        for bit in range(8):
            value |= int(uart_tx.value) << bit
            await Timer(500, unit="ns")
        assert int(uart_tx.value) == 1, (
            f"host UART stop bit low at response byte {byte_index}"
        )
        frame.append(value)
    return bytes(frame)


async def host_read(dut, destination, tag, address):
    response_task = cocotb.start_soon(receive_host_uart_frame(dut))
    await send_host_uart_frame(
        dut, make_host_read_frame(destination, tag, address)
    )
    return await response_task


if "SOC_FIRMWARE_IMAGE" in os.environ:

    async def run_supplied_firmware_checks(dut):
        image, image_path = load_supplied_firmware_image()
        cocotb.start_soon(Clock(dut.clk_i, SYS_PERIOD_NS, unit="ns").start())
        dut.rst_n_i.value = 0
        # Host/peripheral UART inputs and QSPI chip select idle high.
        dut.input_pad_i.value = (1 << 2) | (1 << 3) | (1 << 5)
        dut.bidir_pad_i.value = 0
        dut.flash_miso_i.value = 0

        events = {
            "requests": [[], []],
            "request_details": [[], []],
            "responses": [0, 0],
            "response_errors": [0, 0],
            "boot_write_commits": [0, 0, 0, 0],
            "last_boot_write_done": 0,
        }
        image_ref = [image]
        cocotb.start_soon(spi_nor_model(dut, image_ref))
        cocotb.start_soon(observe_core_transactions(dut, events))

        await reset_dut(dut)
        await with_timeout(
            First(RisingEdge(dut.boot_done_o), RisingEdge(dut.boot_error_o)),
            12,
            timeout_unit="ms",
        )
        assert int(dut.boot_done_o.value) == 1, (
            f"firmware image {image_path} boot failed with error "
            f"{int(dut.boot_error_code_o.value)}"
        )
        assert int(dut.boot_error_o.value) == 0
        assert events["boot_write_commits"] == [256, 256, 256, 256], (
            f"packed image did not commit exactly 256 words per bank: "
            f"{events['boot_write_commits']}"
        )

        for _ in range(100000):
            if (
                int(dut.mailbox0_full_o.value)
                and int(dut.mailbox1_full_o.value)
                and all(events["responses"])
            ):
                break
            await RisingEdge(dut.clk_i)
            await Timer(1, unit="ns")
        assert int(dut.mailbox0_full_o.value) == 1
        assert int(dut.mailbox0_data_o.value) == 0xC0010000
        assert int(dut.mailbox1_full_o.value) == 1
        assert int(dut.mailbox1_data_o.value) == 0xC0010001

        marker_addresses = []
        initialized_addresses = []
        for _ in range(100000):
            marker_addresses = []
            initialized_addresses = []
            for core in range(2):
                marker = 0x600D0000 | core
                stores = [
                    address
                    for operation, address, data in events["request_details"][core]
                    if operation == 2
                    and 0x10000000 <= address < 0x10000400
                    and data == marker
                ]
                initialized = [
                    address
                    for operation, address, data in events["request_details"][core]
                    if operation == 2
                    and 0x10000000 <= address < 0x10000400
                    and data == core + 1
                ]
                marker_addresses.append(stores[-1] if stores else None)
                initialized_addresses.append(initialized[-1] if initialized else None)
            if all(address is not None for address in marker_addresses + initialized_addresses):
                break
            await RisingEdge(dut.clk_i)
            await Timer(1, unit="ns")

        for core in range(2):
            marker = 0x600D0000 | core
            assert marker_addresses[core] is not None, (
                f"core {core} did not store its expected DMEM marker "
                f"0x{marker:08x}; requests={events['request_details'][core]}"
            )
            assert initialized_addresses[core] == 0x10000004, (
                f"core {core} did not store initialized=CORE_ID+1 at "
                f"0x10000004; requests={events['request_details'][core]}"
            )

        # Read each core's actual private DMEM through the host UART -> mesh
        # request/response path, rather than trusting only a write request.
        for core, address in enumerate(marker_addresses):
            for transaction, read_address, expected in (
                (0, address, 0x600D0000 | core),
                (1, initialized_addresses[core], core + 1),
            ):
                tag = 0x70 + 2 * core + transaction
                response = await host_read(dut, core, tag, read_address)
                assert response[:2] == b"\xA5\x5A"
                assert response[2] == 0x80, (
                    f"host read to core {core} returned "
                    f"status 0x{response[2]:02x}"
                )
                assert response[3] == core
                assert response[4] == tag
                assert int.from_bytes(response[5:9], "little") == read_address
                assert int.from_bytes(response[9:13], "little") == expected
                assert int.from_bytes(response[14:16], "little") == host_crc16(
                    response[:14]
                )

        mailbox_response = await host_read(
            dut, 7, 0x7F, 0x40003000
        )
        assert mailbox_response[:2] == b"\xA5\x5A"
        assert mailbox_response[2] == 0x80
        assert mailbox_response[3] == 7
        assert mailbox_response[4] == 0x7F
        assert int.from_bytes(mailbox_response[5:9], "little") == 0x40003000
        assert int.from_bytes(mailbox_response[9:13], "little") == 1, (
            "mailbox status offset 0 must report boot_done in bit 0"
        )
        assert int.from_bytes(mailbox_response[14:16], "little") == host_crc16(
            mailbox_response[:14]
        )

        for core in range(2):
            assert any(address < 1024 for _, address in events["requests"][core]), (
                f"core {core} did not fetch instructions from packed image"
            )

    @cocotb.test()
    async def boots_supplied_rv32e_image_and_checks_mailbox_and_dmem_markers(dut):
        await run_supplied_firmware_checks(dut)
