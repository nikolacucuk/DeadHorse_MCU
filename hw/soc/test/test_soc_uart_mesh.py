"""Real dual-core UART reset, contention and peripheral response isolation."""
from __future__ import annotations

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, First, RisingEdge, Timer, with_timeout
from cocotb.utils import get_sim_time

import test_soc_top as model
from test_soc_qspi_mesh import boot_image, clear_events, observe_mesh_contention


@cocotb.test()
async def test_uart_soc_reset_contention_and_endpoint_isolation(dut):
    cocotb.start_soon(Clock(dut.clk_i, model.SYS_PERIOD_NS, unit="ns").start())
    dut.rst_n_i.value = 0
    dut.input_pad_i.value = (1 << 2) | (1 << 3) | (1 << 5)
    dut.bidir_pad_i.value = 0
    dut.flash_miso_i.value = 0
    events = {}
    clear_events(events)
    old_words = (0x00010000, 0x00020000)
    fresh_words = (0xA1B2C3D4, 0x5A697887)
    image_ref = [boot_image(old_words, model.UART_BASE)]
    cocotb.start_soon(model.spi_nor_model(dut, image_ref))
    cocotb.start_soon(model.observe_core_transactions(dut, events))
    contention = [0]
    observer = cocotb.start_soon(observe_mesh_contention(dut, 4, contention))

    async def first_uart_start():
        await with_timeout(FallingEdge(dut.peripheral_uart_tx_o), 14, timeout_unit="ms")
        return get_sim_time(unit="ns")

    def uart_request_pending():
        valid = int(dut.mesh_core_valid_o.value)
        headers = int(dut.mesh_core_header_o.value)
        data = (int(dut.mesh_core_data0_o.value), int(dut.mesh_core_data1_o.value))
        return any(
            valid & headers & (1 << core) and ((data[core] >> 40) & 0xFF) == 4
            for core in range(2)
        )

    first_start = cocotb.start_soon(first_uart_start())
    await model.reset_dut(dut)
    await with_timeout(First(RisingEdge(dut.boot_done_o), RisingEdge(dut.boot_error_o)),
                       12, timeout_unit="ms")
    assert int(dut.boot_done_o.value) and not int(dut.boot_error_o.value)
    assert events["boot_write_commits"] == [256] * 4
    started = await first_start
    both_writes = False
    for _ in range(400):
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        both_writes = all(
            (2, model.UART_BASE + 8, word) in events["request_details"][core]
            for core, word in enumerate(old_words)
        )
        if both_writes and uart_request_pending():
            break
    else:
        raise AssertionError(
            f"missing two-core UART writes and pending UART request: "
            f"writes={both_writes}, contention={contention[0]}, "
            f"pending={int(dut.mesh_core_valid_o.value)}, "
            f"queued={int(dut.uart_tx_fifo_count_o.value)}, "
            f"requests={[entries[-4:] for entries in events['request_details']]}"
        )
    await with_timeout(FallingEdge(dut.peripheral_uart_tx_o), 6, timeout_unit="us")
    # Deliberately leave RX inside an incomplete 8N1 byte at reset.
    model.set_input_pad_bit(dut, 3, 0)
    await Timer(500, unit="ns")
    for bit in (1, 0, 1):
        model.set_input_pad_bit(dut, 3, bit)
        await Timer(500, unit="ns")
    for _ in range(60):
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if uart_request_pending():
            break
    else:
        raise AssertionError("no UART MMIO request pending during active serial reset")
    assert get_sim_time(unit="ns") - started < 20000, "reset missed the queued UART frame"
    assert int(dut.peripheral_uart_tx_o.value) == 0
    assert int(dut.uart_tx_fifo_count_o.value) >= 1, "no queued UART word at reset"
    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.peripheral_uart_tx_o.value) == 1
    assert int(dut.uart_tx_fifo_count_o.value) == 0
    assert ((int(dut.bidir_pad_oe_o.value) >> 2) & 0xF) == 0
    model.set_input_pad_bit(dut, 3, 1)
    image_ref[0] = boot_image(fresh_words, model.UART_BASE)
    clear_events(events)

    async def receive_fresh_words():
        await with_timeout(RisingEdge(dut.boot_done_o), 12, timeout_unit="ms")
        return [await model.receive_peripheral_uart_word(dut) for _ in range(2)]

    received = cocotb.start_soon(receive_fresh_words())
    await model.reset_dut(dut)
    await with_timeout(First(RisingEdge(dut.boot_done_o), RisingEdge(dut.boot_error_o)),
                       12, timeout_unit="ms")
    assert int(dut.boot_done_o.value) and not int(dut.boot_error_o.value)
    assert events["boot_write_commits"] == [256] * 4
    assert sorted(await received) == sorted(fresh_words), "stale, lost or duplicated UART TX"
    async def reject_extra_uart_tx():
        await FallingEdge(dut.peripheral_uart_tx_o)
        raise AssertionError("unexpected UART TX after both fresh words were received")

    idle_guard = cocotb.start_soon(reject_extra_uart_tx())
    for core, word in enumerate(fresh_words):
        assert (2, model.UART_BASE + 8, word) in events["request_details"][core]
    rx_word = 0xD36A905F
    await model.send_peripheral_uart_bytes(dut, rx_word.to_bytes(4, "big"))
    await Timer(1000, unit="ns")
    for endpoint, address, tag, expected_word in (
        (3, model.QSPI_BASE, 0x71, None),
        (5, 0x40002000, 0x72, None),
        (4, model.UART_BASE, 0x73, None),
        (4, model.UART_BASE + 4, 0x74, rx_word),
    ):
        response = await model.host_read(dut, endpoint, tag, address)
        assert response[:3] == b"\xA5\x5A\x80"
        assert response[3:5] == bytes((endpoint, tag))
        assert int.from_bytes(response[5:9], "little") == address
        assert int.from_bytes(response[14:16], "little") == model.host_crc16(response[:14])
        data = int.from_bytes(response[9:13], "little")
        if expected_word is not None:
            assert data == expected_word, "partial pre-reset RX or other endpoint data leaked"
        else:
            assert bool(data & 1) == (endpoint != 4), (
                f"endpoint RX-empty status mixed: endpoint={endpoint}, status={data:08x}"
            )
    assert int(dut.uart_tx_fifo_count_o.value) == 0
    assert events["response_errors"] == [0, 0]
    for _ in range(50000):
        if contention[0]:
            break
        await RisingEdge(dut.clk_i)
    assert contention[0] > 0, "no simultaneous real-core UART mesh traffic observed"
    idle_guard.cancel()
    observer.cancel()
    model.record_uart_coverage(
        "test_uart_soc_reset_contention_and_endpoint_isolation",
        ["US05.reset-contention-endpoint-isolation"],
    )
