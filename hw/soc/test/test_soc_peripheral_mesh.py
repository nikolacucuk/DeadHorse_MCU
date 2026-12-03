"""Two real mesh initiators contend for the deployed Manchester MMIO endpoint."""
from __future__ import annotations

import json
import os
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

from test_soc_endpoints import header, payload

ADDRESS = 0x40004008


class Initiators:
    def __init__(self, dut) -> None:
        self.dut = dut
        self.valid = [0] * 8
        self.data = [0] * 8
        self.is_header = [0] * 8
        self.drive()
        dut.source_vc_i.value = 0
        dut.sink_ready_i.value = 0xFF

    def drive(self) -> None:
        self.dut.source_valid_i.value = sum(v << i for i, v in enumerate(self.valid))
        self.dut.source_data_i.value = sum(v << (64 * i) for i, v in enumerate(self.data))
        self.dut.source_header_i.value = sum(v << i for i, v in enumerate(self.is_header))

    async def send(self, source: int, tag: int, bit: int) -> None:
        for data, flag in ((header(1, source, 6, tag, ADDRESS), 1), (payload(bit), 0)):
            await FallingEdge(self.dut.clk_i)
            self.data[source], self.is_header[source], self.valid[source] = data, flag, 1
            self.drive()
            for _ in range(1000):
                await RisingEdge(self.dut.clk_i)
                if int(self.dut.source_ready_o.value) & (1 << source):
                    break
            else:
                raise AssertionError(f"source {source} flit stalled")
            await FallingEdge(self.dut.clk_i)
            self.valid[source] = 0
            self.drive()

    async def receive(self, source: int, tag: int) -> None:
        flits = []
        for _ in range(1000):
            await RisingEdge(self.dut.clk_i)
            if int(self.dut.sink_valid_o.value) & int(self.dut.sink_ready_i.value) & (1 << source):
                data = (int(self.dut.sink_data_o.value) >> (64 * source)) & ((1 << 64) - 1)
                flag = (int(self.dut.sink_header_o.value) >> source) & 1
                vc = (int(self.dut.sink_vc_o.value) >> (2 * source)) & 3
                flits.append((data, flag, vc))
                if len(flits) == 2:
                    break
        assert len(flits) == 2, f"source {source} missing response"
        assert [(f[1], f[2]) for f in flits] == [(1, 1), (0, 1)]
        assert flits[0][0] == header(2, 6, source, tag, ADDRESS)
        assert flits[1][0] == payload(0)


async def reset(dut) -> None:
    dut.rst_n_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 1


def witness(case: str, bins: list[str]) -> None:
    name = os.environ.get("COVERAGE_FILE")
    if name:
        path = Path(name)
        values = json.loads(path.read_text()) if path.exists() else {}
        values[case] = bins
        path.write_text(json.dumps(values, sort_keys=True))


@cocotb.test()
async def test_manchester_two_source_contention_and_identity(dut):
    cocotb.start_soon(Clock(dut.clk_i, 25, unit="ns").start())
    initiators = Initiators(dut)
    await reset(dut)
    expected = {(source, tag): (source ^ tag) & 1 for source in (0, 1) for tag in range(16)}
    arrived = []
    transmitted = []
    decoded = []

    async def monitor():
        request_header = None
        while True:
            await RisingEdge(dut.clk_i)
            if int(dut.endpoint_valid_o.value) and int(dut.endpoint_ready_o.value):
                value = int(dut.endpoint_data_o.value)
                assert int(dut.endpoint_vc_o.value) == 0
                if int(dut.endpoint_header_o.value):
                    assert request_header is None
                    request_header = value
                else:
                    assert request_header is not None
                    source = (request_header >> 48) & 0xFF
                    tag = (request_header >> 32) & 0xFF
                    bit = expected[(source, tag)]
                    assert request_header == header(1, source, 6, tag, ADDRESS)
                    assert value == payload(bit)
                    arrived.append(bit)
                    request_header = None
            if int(dut.bit_valid_o.value) and int(dut.bit_ready_o.value):
                transmitted.append(int(dut.bit_data_o.value))
            if int(dut.decoded_valid_o.value):
                decoded.append(int(dut.decoded_bit_o.value))

    monitor_task = cocotb.start_soon(monitor())

    async def producer(source):
        for tag in range(16):
            response = cocotb.start_soon(initiators.receive(source, tag))
            await initiators.send(source, tag, expected[(source, tag)])
            await response

    first = cocotb.start_soon(producer(0))
    second = cocotb.start_soon(producer(1))
    await first
    await second
    for _ in range(50):
        await RisingEdge(dut.clk_i)
    monitor_task.cancel()
    assert len(arrived) == 32
    assert transmitted == arrived
    assert decoded == transmitted
    witness("test_manchester_two_source_contention_and_identity",
            ["MS04.mesh-contention-endpoint-ids"])


@cocotb.test()
async def test_manchester_reset_held_mesh_response_and_recovery(dut):
    cocotb.start_soon(Clock(dut.clk_i, 25, unit="ns").start())
    initiators = Initiators(dut)
    await reset(dut)
    dut.sink_ready_i.value = 0xFE
    await initiators.send(0, 0xA1, 1)
    for _ in range(1000):
        await FallingEdge(dut.clk_i)
        if int(dut.sink_valid_o.value) & 1:
            break
    else:
        raise AssertionError("held response did not reach initiator")
    mask = (1 << 64) - 1
    held = (int(dut.sink_data_o.value) & mask, int(dut.sink_header_o.value) & 1,
            int(dut.sink_vc_o.value) & 3)
    assert held == (header(2, 6, 0, 0xA1, ADDRESS), 1, 1)
    for _ in range(12):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.sink_valid_o.value) & 1
        assert held == (int(dut.sink_data_o.value) & mask, int(dut.sink_header_o.value) & 1,
                        int(dut.sink_vc_o.value) & 3)
    await reset(dut)
    dut.sink_ready_i.value = 0xFF
    for _ in range(20):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert not int(dut.sink_valid_o.value) & 3, "pre-reset response leaked"
    response = cocotb.start_soon(initiators.receive(0, 0xA2))
    await initiators.send(0, 0xA2, 0)
    await response
    witness("test_manchester_reset_held_mesh_response_and_recovery",
            ["MS04.reset-held-response-fresh-service"])
