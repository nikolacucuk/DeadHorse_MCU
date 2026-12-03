"""UART host framing, link backpressure, and response serialization checks."""
# Test flow: bad-CRC host frame is discarded; valid 16-byte frame becomes
# request header+payload flits; a response packet is serialized into UART 8N1
# bytes with checked field order and CRC16 while the request link is stalled.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer, with_timeout

BIT_TIME_NS = 500
EP_HOST = 2
EP_STREAM = 3
PACKET_WRITE = 1
PACKET_RESPONSE = 2
STATUS_OK = 0
ADDRESS = 0x40000008
TAG = 0x35
DATA = 0x1234ABCD
MASK = 0xF


def crc16_ccitt(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def host_frame(op, destination, tag, address, data, mask, corrupt_crc=False):
    frame = bytearray((0xA5, 0x5A, op, destination, tag))
    frame.extend(address.to_bytes(4, "little"))
    frame.extend(data.to_bytes(4, "little"))
    frame.append(mask & 0xF)
    crc = crc16_ccitt(frame)
    if corrupt_crc:
        crc ^= 1
    frame.extend(crc.to_bytes(2, "little"))
    assert len(frame) == 16
    return bytes(frame)


def packet_header(packet_type, source, destination, tag, address):
    return (
        (1 << 60)
        | (packet_type << 56)
        | (source << 48)
        | (destination << 40)
        | (tag << 32)
        | address
    )


def packet_payload(data, status, mask=0xF):
    return (data << 32) | (mask << 28) | (status << 24)


async def send_uart_byte(dut, value):
    dut.uart_rx_i.value = 0
    await Timer(BIT_TIME_NS, unit="ns")
    for bit in range(8):
        dut.uart_rx_i.value = (value >> bit) & 1
        await Timer(BIT_TIME_NS, unit="ns")
    dut.uart_rx_i.value = 1
    await Timer(BIT_TIME_NS, unit="ns")


async def send_uart_frame(dut, frame):
    for byte in frame:
        await send_uart_byte(dut, byte)


async def send_flit(dut, data, is_header, vc):
    dut.link_in_data_i.value = data
    dut.link_in_header_i.value = is_header
    dut.link_in_vc_i.value = vc
    dut.link_in_valid_i.value = 1
    for _ in range(100):
        await RisingEdge(dut.clk_i)
        accepted = int(dut.link_in_ready_o.value)
        await Timer(1, unit="ns")
        if accepted:
            dut.link_in_valid_i.value = 0
            return
    raise AssertionError("host input flit was not accepted")


async def receive_host_packet(dut):
    dut.link_out_ready_i.value = 0
    for _ in range(100):
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.link_out_valid_o.value):
            break
    assert int(dut.link_out_valid_o.value) == 1, (
        "UART frame did not inject a packet; "
        f"crc_errors={int(dut.crc_error_count_o.value)}, "
        f"framing_errors={int(dut.framing_error_count_o.value)}"
    )
    held = (
        int(dut.link_out_data_o.value),
        int(dut.link_out_header_o.value),
        int(dut.link_out_vc_o.value),
    )
    for _ in range(5):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.link_out_valid_o.value) == 1
        assert (
            int(dut.link_out_data_o.value),
            int(dut.link_out_header_o.value),
            int(dut.link_out_vc_o.value),
        ) == held

    flits = []
    dut.link_out_ready_i.value = 1
    for _ in range(100):
        if len(flits) == 2:
            break
        await RisingEdge(dut.clk_i)
        if int(dut.link_out_valid_o.value) and int(dut.link_out_ready_i.value):
            flits.append(
                (
                    int(dut.link_out_data_o.value),
                    int(dut.link_out_header_o.value),
                    int(dut.link_out_vc_o.value),
                )
            )
        await Timer(1, unit="ns")
    dut.link_out_ready_i.value = 0
    assert len(flits) == 2, f"host packet payload missing: {flits!r}"
    assert [flit[1] for flit in flits] == [1, 0]
    assert [flit[2] for flit in flits] == [0, 0]
    return flits[0][0], flits[1][0]


async def inject_response(dut, tag):
    await FallingEdge(dut.clk_i)
    await send_flit(
        dut,
        packet_header(PACKET_RESPONSE, EP_STREAM, EP_HOST, tag, ADDRESS),
        True,
        1,
    )
    await FallingEdge(dut.clk_i)
    await send_flit(dut, packet_payload(DATA, STATUS_OK), False, 1)


async def receive_uart_frame(dut):
    await with_timeout(FallingEdge(dut.uart_tx_o), 100, timeout_unit="us")
    frame = bytearray()
    for byte_index in range(16):
        await Timer(750, unit="ns")
        value = 0
        for bit in range(8):
            value |= int(dut.uart_tx_o.value) << bit
            if bit != 7:
                await Timer(BIT_TIME_NS, unit="ns")
        frame.append(value)
        await Timer(BIT_TIME_NS, unit="ns")
        assert int(dut.uart_tx_o.value) == 1, f"UART stop bit low at byte {byte_index}"
        if byte_index != 15:
            await FallingEdge(dut.uart_tx_o)
    return bytes(frame)


@cocotb.test()
async def validates_uart_crc_packet_backpressure_and_response_frame(dut):
    cocotb.start_soon(Clock(dut.clk_i, 25, unit="ns").start())
    dut.rst_n_i.value = 0
    dut.uart_rx_i.value = 1
    dut.link_in_data_i.value = 0
    dut.link_in_header_i.value = 0
    dut.link_in_vc_i.value = 0
    dut.link_in_valid_i.value = 0
    dut.link_out_ready_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    dut.rst_n_i.value = 1

    bad_frame = host_frame(
        2, EP_STREAM, TAG, ADDRESS, DATA, MASK, corrupt_crc=True
    )
    await send_uart_frame(dut, bad_frame)
    for _ in range(8):
        await RisingEdge(dut.clk_i)
    assert int(dut.crc_error_count_o.value) == 1
    assert int(dut.link_out_valid_o.value) == 0

    valid_frame = host_frame(2, EP_STREAM, TAG, ADDRESS, DATA, MASK)
    await send_uart_frame(dut, valid_frame)
    packet_header_flit, packet_payload_flit = await receive_host_packet(dut)
    assert packet_header_flit == packet_header(
        PACKET_WRITE, EP_HOST, EP_STREAM, TAG, ADDRESS
    )
    assert packet_payload_flit == packet_payload(DATA, STATUS_OK, MASK)

    rx = cocotb.start_soon(receive_uart_frame(dut))
    await inject_response(dut, TAG)
    response = await rx
    assert response[:14] == bytes(
        (
            0xA5,
            0x5A,
            0x80 | STATUS_OK,
            EP_STREAM,
            TAG,
            *ADDRESS.to_bytes(4, "little"),
            *DATA.to_bytes(4, "little"),
            MASK,
        )
    )
    assert int.from_bytes(response[14:16], "little") == crc16_ccitt(response[:14])
