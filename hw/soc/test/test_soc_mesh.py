"""Behavioral checks for the bounded 4x2 SoC packet mesh."""
# Traffic plan: endpoint 0 -> XY route -> endpoint 7; stall each flit, then
# check header/payload order. Reset aborts held headers/payloads; three sources
# contend for one output and must emerge as three intact, non-interleaved pairs.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer


async def send_flit(dut, data, header):
    await FallingEdge(dut.clk_i)
    dut.send_data_i.value = data
    dut.send_header_i.value = header
    dut.send_valid_i.value = 1
    for _ in range(40):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.send_ready_o.value):
            dut.send_valid_i.value = 0
            return
    raise AssertionError("mesh source did not accept a flit")


def packet_header(source, destination, tag):
    return (
        (1 << 60)
        | (1 << 56)
        | (source << 48)
        | (destination << 40)
        | (tag << 32)
        | 0x40003000
    )


async def reset_mesh(dut):
    dut.source_valid_i.value = 0
    dut.send_valid_i.value = 0
    dut.sink_ready_i.value = 0
    dut.recv_ready_i.value = 0
    dut.rst_n_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    for _ in range(3):
        await RisingEdge(dut.clk_i)
    assert int(dut.sink_valid_o.value) == 0


async def inject_contending_packets(dut, packets):
    """Present one header/payload pair per producer without dropping valid."""
    flits = {
        source: [(header, 1), (payload, 0)]
        for source, header, payload in packets
    }
    positions = {source: 0 for source, _, _ in packets}

    for _ in range(200):
        valid = 0
        data = 0
        headers = 0
        vcs = 0
        for source, stream in flits.items():
            index = positions[source]
            if index < len(stream):
                flit_data, is_header = stream[index]
                valid |= 1 << source
                data |= flit_data << (64 * source)
                headers |= is_header << source
                vcs |= 0 << (2 * source)

        await FallingEdge(dut.clk_i)
        dut.source_valid_i.value = valid
        dut.source_data_i.value = data
        dut.source_header_i.value = headers
        dut.source_vc_i.value = vcs
        await Timer(1, unit="ns")
        ready = int(dut.source_ready_o.value)
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        for source in flits:
            if ((valid >> source) & 1) and ((ready >> source) & 1):
                positions[source] += 1
        if all(position == 2 for position in positions.values()):
            dut.source_valid_i.value = 0
            return

    raise AssertionError(f"contending sources stalled: {positions}")


async def pop_stalled_sink_flit(dut, stall_cycles=4):
    for _ in range(200):
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.sink_valid_o.value) & 0x80:
            break
    else:
        raise AssertionError("destination 7 did not receive a mesh flit")

    data = int(dut.sink_data_o.value) >> (64 * 7) & ((1 << 64) - 1)
    header = (int(dut.sink_header_o.value) >> 7) & 1
    vc = (int(dut.sink_vc_o.value) >> 14) & 3
    for _ in range(stall_cycles):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert ((int(dut.sink_valid_o.value) >> 7) & 1) == 1
        assert int(dut.sink_data_o.value) >> (64 * 7) & ((1 << 64) - 1) == data
        assert (int(dut.sink_header_o.value) >> 7) & 1 == header
        assert (int(dut.sink_vc_o.value) >> 14) & 3 == vc

    await FallingEdge(dut.clk_i)
    dut.sink_ready_i.value = 1 << 7
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    dut.sink_ready_i.value = 0
    return header, vc, data


@cocotb.test()
async def forwards_locked_two_flit_packet_and_honors_backpressure(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    dut.rst_n_i.value = 0
    dut.send_valid_i.value = 0
    dut.send_header_i.value = 0
    dut.send_vc_i.value = 0
    dut.send_data_i.value = 0
    dut.recv_ready_i.value = 0
    dut.source_valid_i.value = 0
    dut.source_data_i.value = 0
    dut.source_header_i.value = 0
    dut.source_vc_i.value = 0
    dut.sink_ready_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    await RisingEdge(dut.clk_i)

    header = (1 << 60) | (1 << 56) | (0 << 48) | (7 << 40) | (0x2A << 32) | 0x40003000
    payload = (0x11223344 << 32) | (0xF << 28)

    await send_flit(dut, header, 1)
    await send_flit(dut, payload, 0)

    # Allow the four-hop XY path to fill before checking destination hold.
    for _ in range(40):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.recv_valid_o.value):
            break
    assert int(dut.recv_valid_o.value) == 1

    # The destination holds the packet while the test applies backpressure.
    for _ in range(8):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.recv_valid_o.value) == 1
        assert int(dut.recv_ready_i.value) == 0

    dut.recv_ready_i.value = 1
    received = []
    for _ in range(20):
        await FallingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.recv_valid_o.value):
            received.append(
                (
                    int(dut.recv_header_o.value),
                    int(dut.recv_vc_o.value),
                    int(dut.recv_data_o.value),
                )
            )
            await RisingEdge(dut.clk_i)
            await Timer(1, unit="ns")
        if len(received) == 2:
            break
    expected = [(1, 0, header), (0, 0, payload)]
    assert received == expected, f"received {received!r}, expected {expected!r}"
    await Timer(1, unit="ns")


@cocotb.test()
async def contending_producers_survive_backpressure_and_reset_aborts_stalled_flits(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    dut.send_valid_i.value = 0
    dut.send_header_i.value = 0
    dut.send_vc_i.value = 0
    dut.send_data_i.value = 0
    dut.source_valid_i.value = 0
    dut.source_data_i.value = 0
    dut.source_header_i.value = 0
    dut.source_vc_i.value = 0
    dut.sink_ready_i.value = 0
    dut.recv_ready_i.value = 0
    dut.mem_req_valid_i.value = 0
    dut.mem_req_write_i.value = 0
    dut.mem_req_address_i.value = 0
    dut.mem_req_data_i.value = 0
    dut.mem_req_mask_i.value = 0
    dut.mem_rsp_ready_i.value = 0
    await reset_mesh(dut)

    # Reset while the destination is holding a header must flush it.
    header = packet_header(2, 7, 0x21)
    payload = (0xA1B2C3D4 << 32) | (0xF << 28)
    await inject_contending_packets(dut, [(2, header, payload)])
    held_header = await pop_stalled_sink_flit(dut)
    assert held_header == (1, 0, header)
    await reset_mesh(dut)

    # Consume only the header, then reset while the payload is stalled.
    await inject_contending_packets(
        dut, [(4, packet_header(4, 7, 0x42), 0x55667788 << 32 | (0xF << 28))]
    )
    assert await pop_stalled_sink_flit(dut) == (
        1,
        0,
        packet_header(4, 7, 0x42),
    )
    stalled_payload = await pop_stalled_sink_flit(dut)
    assert stalled_payload[0] == 0
    await reset_mesh(dut)

    # Three independent producers contend for the same local output. The
    # output is stalled on every flit; packet locks must keep each payload
    # paired with its header, and each complete packet must appear once.
    packets = [
        (0, packet_header(0, 7, 0x10), 0x10101010 << 32 | (0xF << 28)),
        (1, packet_header(1, 7, 0x11), 0x11111111 << 32 | (0xF << 28)),
        (3, packet_header(3, 7, 0x13), 0x13131313 << 32 | (0xF << 28)),
    ]
    await inject_contending_packets(dut, packets)

    received = [await pop_stalled_sink_flit(dut) for _ in range(6)]
    assert [flit[0] for flit in received] == [1, 0] * 3
    assert all(flit[1] == 0 for flit in received)
    observed = {
        (received[index][2], received[index + 1][2])
        for index in range(0, len(received), 2)
    }
    expected = {(header, payload) for _, header, payload in packets}
    assert observed == expected, (
        f"contended packets were lost, duplicated, or interleaved: "
        f"received={received!r}"
    )
    for _ in range(8):
        await RisingEdge(dut.clk_i)
        assert int(dut.sink_valid_o.value) & 0x80 == 0
