"""Actual endpoint-6 MMIO adapter plus native codec loopback."""
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Event, FallingEdge, RisingEdge, Timer
import json
import os
from pathlib import Path


coverage_path = Path(os.getenv("MANCH_COVERAGE_FILE", "coverage.json"))


def record_coverage(case, bins):
    coverage_path.parent.mkdir(parents=True, exist_ok=True)
    current = {}
    if coverage_path.exists():
        current = json.loads(coverage_path.read_text(encoding="utf-8"))
    current[case] = sorted(set(bins))
    temporary = coverage_path.with_suffix(coverage_path.suffix + ".tmp")
    temporary.write_text(json.dumps(current, sort_keys=True), encoding="utf-8")
    temporary.replace(coverage_path)


async def tick(dut):
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")


async def monitor_loopback(dut, stats, stop):
    while not stop.is_set():
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        stats["valid"] += int(dut.rx_bit_valid_o.value)
        stats["end"] += int(dut.rx_frame_end_o.value)
        stats["error"] += int(dut.rx_error_o.value)


async def reset(dut):
    dut.rst_n_i.value = 0
    dut.link_in_data_i.value = 0
    dut.link_in_header_i.value = 0
    dut.link_in_vc_i.value = 0
    dut.link_in_valid_i.value = 0
    dut.link_out_ready_i.value = 1
    dut.tx_sink_enable_i.value = 1
    dut.rx_inject_enable_i.value = 0
    dut.rx_inject_valid_i.value = 0
    dut.rx_inject_data_i.value = 0
    await ClockCycles(dut.clk_i, 3)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    await tick(dut)


def header(packet_type, source, destination, tag, address):
    return ((1 << 60) | (packet_type << 56) | (source << 48) |
            (destination << 40) | (tag << 32) | address)


async def send_request(
    dut, packet_type, address, data, tag, version=1, reserved=0
):
    h = ((version << 60) | (packet_type << 56) | (0 << 48) |
         (6 << 40) | (tag << 32) | address)
    p = (data << 32) | (0xF << 28) | reserved
    for word, is_header in ((h, 1), (p, 0)):
        await FallingEdge(dut.clk_i)
        dut.link_in_data_i.value = word
        dut.link_in_header_i.value = is_header
        dut.link_in_vc_i.value = 0
        dut.link_in_valid_i.value = 1
        for _ in range(64):
            ready = int(dut.link_in_ready_o.value)
            await tick(dut)
            if ready:
                break
        else:
            raise AssertionError("bounded MMIO request flit timeout")
    await FallingEdge(dut.clk_i)
    dut.link_in_valid_i.value = 0


async def receive_response(
    dut, expected_tag, expected_address, expected_data=None, expected_status=0
):
    captured = []
    for _ in range(128):
        if (int(dut.link_out_valid_o.value) and
                int(dut.link_out_ready_i.value)):
            captured.append((int(dut.link_out_data_o.value),
                             int(dut.link_out_header_o.value),
                             int(dut.link_out_vc_o.value)))
            await tick(dut)
            if len(captured) == 2:
                break
        else:
            await tick(dut)
    assert len(captured) == 2, "bounded response packet timeout"
    h, is_header, header_vc = captured[0]
    p, is_payload, payload_vc = captured[1]
    assert (is_header, is_payload) == (1, 0)
    assert ((h >> 60) & 0xF) == 1
    assert ((h >> 56) & 0xF) == 2
    assert ((h >> 48) & 0xFF) == 6
    assert ((h >> 40) & 0xFF) == 0
    assert ((h >> 32) & 0xFF) == expected_tag
    assert (h & 0xFFFFFFFF) == expected_address
    assert (header_vc, payload_vc) == (1, 1)
    assert ((p >> 24) & 0xF) == expected_status
    assert (p & 0xFFFFFF) == 0
    if expected_data is not None:
        assert ((p >> 32) & 0xFFFFFFFF) == expected_data
    return (p >> 32) & 0xFFFFFFFF


async def mmio_read(dut, address, tag, status=0, data=None):
    await send_request(dut, 0, address, 0, tag)
    return await receive_response(
        dut, tag, address, expected_data=data, expected_status=status
    )


async def mmio_write(dut, address, value, tag, status=0):
    await send_request(dut, 1, address, value, tag)
    return await receive_response(
        dut, tag, address, expected_data=0, expected_status=status
    )


def fifo_counts(status_word):
    return (status_word >> 11) & 0x1F, (status_word >> 6) & 0x1F


def fifo_flags(status_word):
    return status_word & 0xF


async def inject_rx_word(dut, bit):
    await FallingEdge(dut.clk_i)
    dut.rx_inject_data_i.value = bit
    dut.rx_inject_valid_i.value = 1
    await tick(dut)
    await FallingEdge(dut.clk_i)
    dut.rx_inject_valid_i.value = 0


@cocotb.test()
async def test_behavior_ms01_mmio_bit_push_loopback_and_rx_pop(dut):
    """MS01 actual endpoint flits enqueue one bit and read one zero-extended bit."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    for tag, bit in enumerate((0, 1, 1, 0, 1)):
        await send_request(dut, 1, 0x40004008, bit | (0xFFFFFFFE << 0), tag)
        await receive_response(dut, tag, 0x40004008, 0)
        # TX last is tied high in the deployed binding, so each FIFO item is a
        # separate final frame. Allow the codec and synchronous RX to retire.
        for _ in range(16):
            await tick(dut)
        await send_request(dut, 0, 0x40004004, 0, tag + 0x20)
        value = await receive_response(dut, tag + 0x20, 0x40004004)
        assert value == bit, f"MMIO bit read {value}, expected {bit}"
    record_coverage("test_behavior_ms01_mmio_bit_push_loopback_and_rx_pop", [
        "MS01.endpoint6-address", "MS01.low-bit-only-write",
        "MS01.zero-extended-read", "MS01.ordered-exactly-once",
        "MS04.endpoint-tag-address-response-vc"
    ])


@cocotb.test()
async def test_behavior_ms02_endpoint6_final_frames_and_idle_recovery(dut):
    """MS02 repeated endpoint-6 pushes decode as isolated final frames."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    stats = {"valid": 0, "end": 0, "error": 0}
    stop = Event()
    cocotb.start_soon(monitor_loopback(dut, stats, stop))
    expected = [1, 0, 1]
    for tag, bit in enumerate(expected):
        await send_request(dut, 1, 0x40004008, bit, 0x60 + tag)
        await receive_response(dut, 0x60 + tag, 0x40004008, 0)
        for _ in range(14):
            await tick(dut)
        await send_request(dut, 0, 0x40004004, 0, 0x70 + tag)
        observed = await receive_response(dut, 0x70 + tag, 0x40004004)
        assert observed == bit
    stop.set()
    await tick(dut)
    assert stats == {"valid": 3, "end": 3, "error": 0}, stats
    record_coverage("test_behavior_ms02_endpoint6_final_frames_and_idle_recovery", [
        "MS02.tx-last-hardwired-final", "MS02.repeated-final-frame-idle",
        "MS02.rx-last-sample-frame-end", "MS05.internal-loopback-no-external-drive"
    ])


@cocotb.test()
async def test_behavior_ms04_invalid_mmio_requests_have_no_fifo_side_effect(dut):
    """MS04 actual endpoint rejects bad version/reserved/address before mutation."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    await send_request(dut, 1, 0x4000400C, 1, 0x31)
    await receive_response(
        dut, 0x31, 0x4000400C, expected_status=1
    )  # BAD_ADDRESS
    await send_request(
        dut, 1, 0x40004008, 1, 0x32, version=2
    )
    await receive_response(
        dut, 0x32, 0x40004008, expected_status=2
    )  # BAD_PACKET
    await send_request(
        dut, 1, 0x40004008, 1, 0x33, reserved=1
    )
    await receive_response(
        dut, 0x33, 0x40004008, expected_status=2
    )  # BAD_PACKET
    await send_request(dut, 0, 0x40004000, 0, 0x34)
    status = await receive_response(dut, 0x34, 0x40004000)
    assert status == 5  # TX and RX FIFO remain empty
    record_coverage(
        "test_behavior_ms04_invalid_mmio_requests_have_no_fifo_side_effect",
        [
            "MS04.bad-local-address",
            "MS04.bad-version",
            "MS04.reserved-nonzero",
            "MS04.reject-no-fifo-mutation",
        ],
    )


@cocotb.test()
async def test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation(dut):
    """Fill the actual depth-four TX FIFO under sink backpressure, then drain."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    await FallingEdge(dut.clk_i)
    dut.tx_sink_enable_i.value = 0

    accepted_bits = [1, 0, 1, 1]
    for tag, bit in enumerate(accepted_bits):
        await mmio_write(dut, 0x40004008, bit, 0x80 + tag)

    status = await mmio_read(dut, 0x40004000, 0x88)
    tx_count, rx_count = fifo_counts(status)
    assert (tx_count, rx_count) == (4, 0), f"unexpected FIFO status {status:#010x}"
    assert fifo_flags(status) == 0b1001  # TX full, RX empty

    await mmio_write(dut, 0x40004008, 0, 0x89, status=3)  # FIFO_FULL
    status = await mmio_read(dut, 0x40004000, 0x8A)
    assert fifo_counts(status) == (4, 0), "rejected write mutated TX FIFO"

    await FallingEdge(dut.clk_i)
    dut.tx_sink_enable_i.value = 1
    await ClockCycles(dut.clk_i, 64)
    status = await mmio_read(dut, 0x40004000, 0x8B)
    tx_count, rx_count = fifo_counts(status)
    assert (tx_count, rx_count) == (0, 4)
    assert fifo_flags(status) == 0b0110  # TX empty, RX full
    assert int(dut.drop_count_o.value) == 0

    emitted_bits = []
    for index in range(4):
        emitted_bits.append(await mmio_read(
            dut, 0x40004004, 0x90 + index
        ) & 1)
    assert emitted_bits == accepted_bits
    assert emitted_bits == accepted_bits[:4], "TX/RX conservation mismatch"

    status = await mmio_read(dut, 0x40004000, 0x98)
    assert fifo_counts(status) == (0, 0)
    assert fifo_flags(status) == 0b0101  # both FIFOs empty
    await mmio_read(dut, 0x40004004, 0x99, status=4)  # FIFO_EMPTY
    assert int(dut.drop_count_o.value) == 0
    record_coverage(
        "test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation",
        ["MS03.tx-fifo-depth-full-drain"],
    )


@cocotb.test()
async def test_behavior_ms03_rx_fifo_natural_full_drop_and_ordered_drain(dut):
    """Natural codec loopback traffic fills RX FIFO and drops only excess bits."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    offered = [1, 0, 1, 1, 0, 0, 1, 0]
    for tag, bit in enumerate(offered):
        await mmio_write(dut, 0x40004008, bit, 0xA0 + tag)
        # Allow endpoint TX, full Manchester cell, RX sampling, and frame end.
        await ClockCycles(dut.clk_i, 20)

    retained = offered[:4]
    dropped = len(offered) - len(retained)
    status = await mmio_read(dut, 0x40004000, 0xA8)
    assert fifo_counts(status) == (0, 4)
    assert fifo_flags(status) == 0b0110  # TX empty, RX full
    assert int(dut.drop_count_o.value) == dropped
    assert await mmio_read(dut, 0x4000400C, 0xA9) == dropped

    observed = [
        await mmio_read(dut, 0x40004004, 0xB0 + index) & 1
        for index in range(4)
    ]
    assert observed == retained
    assert len(observed) + dropped == len(offered)
    status = await mmio_read(dut, 0x40004000, 0xB8)
    assert fifo_counts(status) == (0, 0)
    assert fifo_flags(status) == 0b0101
    record_coverage(
        "test_behavior_ms03_rx_fifo_natural_full_drop_and_ordered_drain",
        ["MS03.rx-fifo-depth-full-drain"],
    )


@cocotb.test()
async def test_behavior_ms03_fifo_errors_and_saturating_drop_counter(dut):
    """Check FIFO_FULL/FIFO_EMPTY and natural plus counter-limit RX drops."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    await FallingEdge(dut.clk_i)
    dut.tx_sink_enable_i.value = 0
    dut.rx_inject_enable_i.value = 1
    for tag, bit in enumerate((1, 0, 1, 0)):
        await mmio_write(dut, 0x40004008, bit, 0xC0 + tag)
    status = await mmio_read(dut, 0x40004000, 0xC4)
    assert fifo_counts(status) == (4, 0), f"unexpected FIFO status {status:#010x}"
    assert fifo_flags(status) == 0b1001
    await mmio_write(dut, 0x40004008, 1, 0xC5, status=3)

    # Fill the non-backpressurable endpoint RX FIFO through its public stream
    # input, then hold valid while full to exercise the 16-bit saturating drop
    # counter. No internal state is forced.
    for bit in (1, 0, 0, 1):
        await inject_rx_word(dut, bit)
    status = await mmio_read(dut, 0x40004000, 0xC6)
    assert fifo_counts(status) == (4, 4), f"unexpected FIFO status {status:#010x}"
    assert fifo_flags(status) == 0b1010
    assert int(dut.drop_count_o.value) == 0

    await FallingEdge(dut.clk_i)
    dut.rx_inject_data_i.value = 1
    dut.rx_inject_valid_i.value = 1
    # Four previous natural drops are covered by the dedicated loopback test;
    # this controlled continuous stream reaches 0xffff exactly from zero.
    await ClockCycles(dut.clk_i, 65535)
    await Timer(1, unit="ns")
    assert int(dut.drop_count_o.value) == 0xFFFF
    await ClockCycles(dut.clk_i, 1)
    await Timer(1, unit="ns")
    assert int(dut.drop_count_o.value) == 0xFFFF, "drop counter wrapped"
    await FallingEdge(dut.clk_i)
    dut.rx_inject_valid_i.value = 0
    assert await mmio_read(dut, 0x4000400C, 0xC7) == 0xFFFF

    retained = []
    for index in range(4):
        retained.append(await mmio_read(
            dut, 0x40004004, 0xD0 + index
        ) & 1)
    assert retained == [1, 0, 0, 1]
    status = await mmio_read(dut, 0x40004000, 0xD8)
    assert fifo_counts(status) == (4, 0)
    assert fifo_flags(status) == 0b1001  # TX still full, RX now empty
    await mmio_read(dut, 0x40004004, 0xD9, status=4)
    record_coverage(
        "test_behavior_ms03_fifo_errors_and_saturating_drop_counter",
        ["MS03.full-empty-errors-drop-saturation"],
    )


@cocotb.test()
async def test_behavior_ms03_simultaneous_rx_arrival_and_mmio_pop(dut):
    """A same-edge stream arrival and RX pop conserve count and ordering."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    await FallingEdge(dut.clk_i)
    dut.rx_inject_enable_i.value = 1
    await inject_rx_word(dut, 0)
    status = await mmio_read(dut, 0x40004000, 0xE0)
    assert fifo_counts(status) == (0, 1)

    await send_request(dut, 0, 0x40004004, 0, 0xE1)
    # send_request returns on the falling edge immediately before the endpoint
    # consumes this assembled read packet at the next rising edge.
    dut.rx_inject_data_i.value = 1
    dut.rx_inject_valid_i.value = 1
    await Timer(1, unit="ns")
    assert int(dut.rx_fifo_simul_rw_o.value) == 1, (
        "fixture did not align RX write with MMIO RX pop"
    )
    await tick(dut)
    await FallingEdge(dut.clk_i)
    dut.rx_inject_valid_i.value = 0
    first = await receive_response(dut, 0xE1, 0x40004004)
    assert first == 0, "same-cycle pop returned new arrival instead of old head"
    second = await mmio_read(dut, 0x40004004, 0xE2)
    assert second == 1, "same-cycle arrival was lost or reordered"
    status = await mmio_read(dut, 0x40004000, 0xE3)
    assert fifo_counts(status) == (0, 0)
    record_coverage(
        "test_behavior_ms03_simultaneous_rx_arrival_and_mmio_pop",
        ["MS03.simultaneous-rx-arrival-and-pop"],
    )


@cocotb.test()
async def test_behavior_ms03_backpressured_response_flit_stability_and_order(dut):
    """Response header/payload remain stable while stalled and stay ordered."""
    cocotb.start_soon(cocotb.clock.Clock(dut.clk_i, 25, unit="ns").start())
    await reset(dut)
    await FallingEdge(dut.clk_i)
    dut.link_out_ready_i.value = 0
    await send_request(dut, 0, 0x40004000, 0, 0xF1)

    for _ in range(128):
        if int(dut.link_out_valid_o.value):
            break
        await tick(dut)
    else:
        raise AssertionError("bounded stalled response-header timeout")
    header_word = int(dut.link_out_data_o.value)
    header_vc = int(dut.link_out_vc_o.value)
    assert int(dut.link_out_header_o.value) == 1
    assert header_vc == 1
    for _ in range(6):
        assert int(dut.link_out_valid_o.value) == 1
        assert int(dut.link_out_header_o.value) == 1
        assert int(dut.link_out_data_o.value) == header_word
        assert int(dut.link_out_vc_o.value) == header_vc
        await tick(dut)

    # Queue a second request behind the blocked response packet.
    await send_request(dut, 0, 0x4000400C, 0, 0xF2)
    assert int(dut.link_in_ready_o.value) == 0

    await FallingEdge(dut.clk_i)
    dut.link_out_ready_i.value = 1
    await tick(dut)  # accept only the response header
    assert int(dut.link_out_valid_o.value) == 1
    assert int(dut.link_out_header_o.value) == 0
    payload_word = int(dut.link_out_data_o.value)
    payload_vc = int(dut.link_out_vc_o.value)
    assert payload_vc == 1
    await FallingEdge(dut.clk_i)
    dut.link_out_ready_i.value = 0
    for _ in range(6):
        assert int(dut.link_out_valid_o.value) == 1
        assert int(dut.link_out_header_o.value) == 0
        assert int(dut.link_out_data_o.value) == payload_word
        assert int(dut.link_out_vc_o.value) == payload_vc
        await tick(dut)

    await FallingEdge(dut.clk_i)
    dut.link_out_ready_i.value = 1
    await tick(dut)  # accept response A payload
    assert int(dut.link_out_valid_o.value) == 0

    assert ((header_word >> 32) & 0xFF) == 0xF1
    assert (header_word & 0xFFFFFFFF) == 0x40004000
    assert ((payload_word >> 24) & 0xF) == 0
    assert ((payload_word >> 32) & 0xFFFFFFFF) == 0x00000005
    # The queued second request must be serviced only after response A completes.
    second = await receive_response(dut, 0xF2, 0x4000400C, expected_data=0)
    assert second == 0
    record_coverage(
        "test_behavior_ms03_backpressured_response_flit_stability_and_order",
        ["MS03.backpressured-response-flits"],
    )
