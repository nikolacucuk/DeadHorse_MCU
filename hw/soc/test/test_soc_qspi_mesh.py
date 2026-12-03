"""Booted dual-core QSPI contention and selected-slave reset recovery."""
from __future__ import annotations

import json
import os
from pathlib import Path
import zlib

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, First, RisingEdge, Timer, with_timeout

import test_soc_top as model


def boot_image(words: tuple[int, int], base: int = model.QSPI_BASE) -> bytes:
    image = bytearray(model.make_mmio_peripheral_boot_image())
    for core, word in enumerate(words):
        segment = bytearray(model.make_mmio_rx_to_mailbox_program(base, word, 4 + core * 4))
        # Both cores keep polling; the host drains RX after both words arrive.
        segment[28:32] = model.encode_bne(0, 1, -12).to_bytes(4, "little")
        bank = core * 2
        start = 32 + bank * 1024
        image[start:start + 1024] = segment
        image[8 + bank * 4:12 + bank * 4] = zlib.crc32(segment).to_bytes(4, "little")
    image[24:28] = zlib.crc32(image[:24]).to_bytes(4, "little")
    return bytes(image)


def clear_events(events) -> None:
    events.update(
        requests=[[], []], request_details=[[], []], responses=[0, 0],
        response_errors=[0, 0], boot_write_commits=[0, 0, 0, 0], last_boot_write_done=0,
    )


async def observe_mesh_contention(dut, endpoint: int, contention: list[int]) -> None:
    destinations: list[int | None] = [None, None]
    while True:
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if not int(dut.rst_n_i.value):
            destinations = [None, None]
            continue
        valid = int(dut.mesh_core_valid_o.value)
        heads = int(dut.mesh_core_header_o.value)
        data = (int(dut.mesh_core_data0_o.value), int(dut.mesh_core_data1_o.value))
        for core in range(2):
            if valid & heads & (1 << core):
                destinations[core] = (data[core] >> 40) & 0xFF
        if valid == 3 and destinations == [endpoint, endpoint]:
            contention[0] += 1


async def wait_queued_words(dut, events, words: tuple[int, int]) -> None:
    await with_timeout(First(RisingEdge(dut.boot_done_o), RisingEdge(dut.boot_error_o)),
                       12, timeout_unit="ms")
    assert int(dut.boot_done_o.value) == 1
    assert int(dut.boot_error_o.value) == 0
    assert events["boot_write_commits"] == [256] * 4
    for _ in range(100000):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.qspi_tx_fifo_count_o.value) == 2:
            break
    else:
        raise AssertionError("both real cores did not enqueue their QSPI words")
    for core, word in enumerate(words):
        assert (2, model.QSPI_BASE + 8, word) in events["request_details"][core]
    assert int(dut.qspi_stream_valid_o.value) == 1
    assert int(dut.qspi_stream_data_o.value) in words
    assert ((int(dut.bidir_pad_oe_o.value) >> 2) & 0xF) == 0


@cocotb.test()
async def test_qspi_mesh_contention_reset_and_wire_order(dut):
    cocotb.start_soon(Clock(dut.clk_i, model.SYS_PERIOD_NS, unit="ns").start())
    dut.rst_n_i.value = 0
    dut.input_pad_i.value = (1 << 2) | (1 << 3) | (1 << 5)
    dut.bidir_pad_i.value = 0
    dut.flash_miso_i.value = 0
    events = {}
    clear_events(events)
    old_words = (0xDEADBEEF, 0xA1B2C3D4)
    new_words = (0x01234567, 0x89ABCDEF)
    image_ref = [boot_image(old_words)]
    cocotb.start_soon(model.spi_nor_model(dut, image_ref))
    cocotb.start_soon(model.observe_core_transactions(dut, events))
    contention = [0]

    observer = cocotb.start_soon(observe_mesh_contention(dut, 3, contention))
    await model.reset_dut(dut)
    await wait_queued_words(dut, events, old_words)
    for _ in range(50000):
        if contention[0] and all(sum(op == 1 and addr == model.QSPI_BASE
                                    for op, addr in reqs) >= 3 for reqs in events["requests"]):
            break
        await RisingEdge(dut.clk_i)
    assert contention[0] > 0, "no simultaneous real-core QSPI mesh traffic observed"
    assert int(dut.qspi_tx_fifo_count_o.value) == 2, "CS-high retired queued TX"

    model.set_input_pad_bit(dut, 4, 0)
    model.set_input_pad_bit(dut, 5, 0)
    await Timer(400, unit="ns")
    partial_tx = 0
    for nibble in (0xA, 0x5, 0xA):
        model.set_qspi_input_nibble(dut, nibble)
        await Timer(250, unit="ns")
        assert ((int(dut.bidir_pad_oe_o.value) >> 2) & 0xF) == 0xF
        partial_tx = (partial_tx << 4) | ((int(dut.bidir_pad_o.value) >> 2) & 0xF)
        model.set_input_pad_bit(dut, 4, 1)
        await Timer(250, unit="ns")
        model.set_input_pad_bit(dut, 4, 0)
        await Timer(250, unit="ns")
    assert partial_tx in {word >> 20 for word in old_words}
    assert int(dut.qspi_tx_fifo_count_o.value) >= 1
    assert not int(dut.mailbox0_full_o.value) and not int(dut.mailbox1_full_o.value)

    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.qspi_tx_fifo_count_o.value) == 0
    assert ((int(dut.bidir_pad_oe_o.value) >> 2) & 0xF) == 0
    model.set_input_pad_bit(dut, 5, 1)
    image_ref[0] = boot_image(new_words)
    clear_events(events)
    await model.reset_dut(dut)
    await wait_queued_words(dut, events, new_words)
    receive_words = (0xA55AA55A, 0x5AA55AA5)
    pending = set(new_words)
    for index, received in enumerate(receive_words):
        transmitted = await model.qspi_full_duplex_word(
            dut, received, select=index == 0, deselect=index == len(receive_words) - 1,
        )
        assert transmitted in pending, f"lost, duplicated or pre-reset TX word {transmitted:08x}"
        pending.remove(transmitted)
    assert not pending
    for index, received in enumerate(receive_words):
        tag = 0x60 + index
        address = model.QSPI_BASE + 4
        response = await model.host_read(dut, 3, tag, address)
        assert response[:2] == b"\xA5\x5A"
        assert response[2] == 0x80
        assert response[3:5] == bytes((3, tag))
        assert int.from_bytes(response[5:9], "little") == address
        assert int.from_bytes(response[9:13], "little") == received
        assert int.from_bytes(response[14:16], "little") == model.host_crc16(response[:14])
    assert int(dut.qspi_tx_fifo_count_o.value) == 0
    assert events["response_errors"] == [0, 0]
    observer.cancel()
    filename = os.environ.get("COVERAGE_FILE")
    if filename:
        path = Path(filename)
        path.write_text(json.dumps({
            "test_qspi_mesh_contention_reset_and_wire_order":
                ["QS05.actual-soc-reset-contention-regression"]
        }, sort_keys=True))
