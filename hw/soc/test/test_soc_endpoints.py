"""Mailbox and peripheral stream endpoint protocol/boundary checks."""
# Stimulus/expected path:
#   mailbox bad/empty -> status errors; valid write -> full -> peer read -> empty
#   unbackpressured RX overflow -> drop counter; TX writes -> FIFO -> ordered reads
#   flit response held under ready=0 must keep valid/data/header/VC stable.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

PKT_READ = 0
PKT_WRITE = 1
STATUS_OK = 0
STATUS_BAD_ADDRESS = 1
STATUS_BAD_PACKET = 2
STATUS_FIFO_FULL = 3
STATUS_FIFO_EMPTY = 4
STATUS_NOT_SUPPORTED = 7
EP_CLOCKED = 0
EP_FOUR_PHASE = 1
EP_HOST = 2
EP_STREAM = 3
EP_MAILBOX = 7
MAILBOX_BASE = 0x40003000
STREAM_BASE = 0x40000000


def header(packet_type, source, destination, tag, address, version=1):
    return (
        (version << 60)
        | (packet_type << 56)
        | (source << 48)
        | (destination << 40)
        | (tag << 32)
        | address
    )


def payload(data=0, reserved=0):
    return (data << 32) | (0xF << 28) | reserved


async def reset(dut):
    dut.rst_n_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    dut.rst_n_i.value = 1
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")


async def send_flit(dut, prefix, data, is_header, vc=0):
    getattr(dut, f"{prefix}_in_data_i").value = data
    getattr(dut, f"{prefix}_in_header_i").value = is_header
    getattr(dut, f"{prefix}_in_vc_i").value = vc
    getattr(dut, f"{prefix}_in_valid_i").value = 1
    for _ in range(100):
        await RisingEdge(dut.clk_i)
        accepted = int(getattr(dut, f"{prefix}_in_ready_o").value)
        await Timer(1, unit="ns")
        if accepted:
            getattr(dut, f"{prefix}_in_valid_i").value = 0
            return
    raise AssertionError(f"{prefix} input flit was not accepted")


async def send_packet(
    dut,
    prefix,
    packet_type,
    source,
    destination,
    address,
    data=0,
    tag=1,
    version=1,
    reserved=0,
):
    await FallingEdge(dut.clk_i)
    await send_flit(
        dut,
        prefix,
        header(packet_type, source, destination, tag, address, version),
        True,
    )
    await FallingEdge(dut.clk_i)
    await send_flit(dut, prefix, payload(data, reserved), False)


async def receive_packet(dut, prefix, hold_backpressure=False):
    valid = getattr(dut, f"{prefix}_out_valid_o")
    ready = getattr(dut, f"{prefix}_out_ready_i")
    data = getattr(dut, f"{prefix}_out_data_o")
    header_flag = getattr(dut, f"{prefix}_out_header_o")
    vc = getattr(dut, f"{prefix}_out_vc_o")
    ready.value = 0

    for _ in range(100):
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(valid.value):
            break
    assert int(valid.value) == 1, f"{prefix} response did not arrive"

    if hold_backpressure:
        held = (int(data.value), int(header_flag.value), int(vc.value))
        for _ in range(5):
            await RisingEdge(dut.clk_i)
            await Timer(1, unit="ns")
            assert int(valid.value) == 1
            assert (int(data.value), int(header_flag.value), int(vc.value)) == held

    flits = []
    ready.value = 1
    for _ in range(100):
        if len(flits) == 2:
            break
        await RisingEdge(dut.clk_i)
        if int(valid.value) and int(ready.value):
            flits.append(
                (int(data.value), int(header_flag.value), int(vc.value))
            )
        await Timer(1, unit="ns")
    ready.value = 0
    assert len(flits) == 2, (
        f"{prefix} response payload flit did not arrive; "
        f"valid={int(valid.value)}, ready={int(ready.value)}, "
        f"header={int(header_flag.value)}, data=0x{int(data.value):016x}, "
        f"captured={flits!r}"
    )
    assert [flit[1] for flit in flits] == [1, 0]
    assert flits[0][2] == 1, "responses must use the response virtual channel"
    assert flits[1][2] == 1
    return flits[0][0], flits[1][0]


async def mailbox_transaction(dut, **kwargs):
    await send_packet(dut, "mailbox", destination=EP_MAILBOX, **kwargs)
    return await receive_packet(dut, "mailbox", hold_backpressure=True)


async def stream_transaction(dut, **kwargs):
    await send_packet(dut, "stream", destination=EP_STREAM, **kwargs)
    return await receive_packet(dut, "stream")


def decode_response(flits):
    response_header, response_payload = flits
    status = (response_payload >> 24) & 0xF
    data = (response_payload >> 32) & 0xFFFFFFFF
    return response_header, status, data


@cocotb.test()
async def checks_mailbox_protocol_reset_and_stream_fifo_boundaries(dut):
    cocotb.start_soon(Clock(dut.clk_i, 25, unit="ns").start())
    dut.boot_done_i.value = 1
    dut.boot_error_i.value = 0
    dut.boot_error_code_i.value = 0
    for prefix in ("mailbox", "stream"):
        getattr(dut, f"{prefix}_in_valid_i").value = 0
        getattr(dut, f"{prefix}_in_data_i").value = 0
        getattr(dut, f"{prefix}_in_header_i").value = 0
        getattr(dut, f"{prefix}_in_vc_i").value = 0
        getattr(dut, f"{prefix}_out_ready_i").value = 0
    dut.stream_rx_data_i.value = 0
    dut.stream_rx_valid_i.value = 0
    dut.stream_tx_ready_i.value = 0
    await reset(dut)

    # Mailbox empty, bad-address, malformed, and bad-source responses.
    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_READ,
            source=EP_FOUR_PHASE,
            address=MAILBOX_BASE + 4,
        )
    )
    assert status == STATUS_FIFO_EMPTY

    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_READ,
            source=EP_CLOCKED,
            address=MAILBOX_BASE + 12,
        )
    )
    assert status == STATUS_BAD_ADDRESS

    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_READ,
            source=EP_CLOCKED,
            address=MAILBOX_BASE,
            reserved=1,
        )
    )
    assert status == STATUS_BAD_PACKET

    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_WRITE,
            source=EP_FOUR_PHASE,
            address=MAILBOX_BASE + 4,
            data=0xBAD,
        )
    )
    assert status == STATUS_NOT_SUPPORTED

    # A valid write fills mailbox0; response flits must remain stable while
    # the network destination applies backpressure.
    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_WRITE,
            source=EP_CLOCKED,
            address=MAILBOX_BASE + 4,
            data=0x51A7,
            tag=5,
        )
    )
    assert status == STATUS_OK

    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_WRITE,
            source=EP_CLOCKED,
            address=MAILBOX_BASE + 4,
            data=0x62B8,
            tag=6,
        )
    )
    assert status == STATUS_FIFO_FULL

    response = await mailbox_transaction(
        dut,
        packet_type=PKT_READ,
        source=EP_FOUR_PHASE,
        address=MAILBOX_BASE + 4,
        tag=7,
    )
    _, status, data = decode_response(response)
    assert (status, data) == (STATUS_OK, 0x51A7)

    _, status, _ = decode_response(
        await mailbox_transaction(
            dut,
            packet_type=PKT_READ,
            source=EP_FOUR_PHASE,
            address=MAILBOX_BASE + 4,
            tag=8,
        )
    )
    assert status == STATUS_FIFO_EMPTY

    # Reset during a partial request must discard its saved header; an
    # orphan payload is malformed and must not generate a mailbox response.
    await FallingEdge(dut.clk_i)
    await send_flit(
        dut,
        "mailbox",
        header(PKT_READ, EP_CLOCKED, EP_MAILBOX, 9, MAILBOX_BASE),
        True,
    )
    await reset(dut)
    malformed_before = int(dut.mailbox_malformed_o.value)
    await FallingEdge(dut.clk_i)
    await send_flit(dut, "mailbox", payload(), False)
    assert int(dut.mailbox_malformed_o.value) == malformed_before + 1
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    assert int(dut.mailbox_out_valid_o.value) == 0

    # Non-backpressurable peripheral RX drops beyond the depth-2 boundary.
    for value in (0x11, 0x22, 0x33):
        await FallingEdge(dut.clk_i)
        dut.stream_rx_data_i.value = value
        dut.stream_rx_valid_i.value = 1
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
    dut.stream_rx_valid_i.value = 0
    assert int(dut.stream_drop_count_o.value) == 1

    # Fill the depth-2 peripheral TX FIFO and check its full response.
    for tag, value in ((10, 0xA1), (11, 0xB2)):
        _, status, _ = decode_response(
            await stream_transaction(
                dut,
                packet_type=PKT_WRITE,
                source=EP_HOST,
                address=STREAM_BASE + 8,
                data=value,
                tag=tag,
            )
        )
        assert status == STATUS_OK

    _, status, _ = decode_response(
        await stream_transaction(
            dut,
            packet_type=PKT_WRITE,
            source=EP_HOST,
            address=STREAM_BASE + 8,
            data=0xC3,
            tag=12,
        )
    )
    assert status == STATUS_FIFO_FULL

    assert int(dut.stream_tx_valid_o.value) == 1
    assert int(dut.stream_tx_data_o.value) == 0xA1
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.stream_tx_data_o.value) == 0xA1
    dut.stream_tx_ready_i.value = 1
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.stream_tx_data_o.value) == 0xB2
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.stream_tx_valid_o.value) == 0

    # RX FIFO ordering, empty-read status, and status/drop counters.
    for expected in (0x11, 0x22):
        _, status, data = decode_response(
            await stream_transaction(
                dut,
                packet_type=PKT_READ,
                source=EP_HOST,
                address=STREAM_BASE + 4,
                tag=20 + expected,
            )
        )
        assert status == STATUS_OK
        assert data & 0xFF == expected

    _, status, _ = decode_response(
        await stream_transaction(
            dut,
            packet_type=PKT_READ,
            source=EP_HOST,
            address=STREAM_BASE + 4,
            tag=30,
        )
    )
    assert status == STATUS_FIFO_EMPTY

    _, status, data = decode_response(
        await stream_transaction(
            dut,
            packet_type=PKT_READ,
            source=EP_HOST,
            address=STREAM_BASE + 12,
            tag=31,
        )
    )
    assert status == STATUS_OK
    assert data == 1
