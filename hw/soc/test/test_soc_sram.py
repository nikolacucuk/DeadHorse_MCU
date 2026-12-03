"""Serialized 32-bit access tests for one functional 1024x8 macro model."""
# Access sequence: full-word write/read -> masked lane update/read -> address
# at 1024 returns error. The byte-level macro model is exercised through the
# production 32-bit word service, not by poking its internal storage directly.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge


async def memory_request(dut, write, address, data=0, mask=0xF):
    dut.mem_req_write_i.value = int(write)
    dut.mem_req_address_i.value = address
    dut.mem_req_data_i.value = data
    dut.mem_req_mask_i.value = mask
    dut.mem_req_valid_i.value = 1
    while True:
        await RisingEdge(dut.clk_i)
        if int(dut.mem_req_ready_o.value):
            break
    dut.mem_req_valid_i.value = 0
    while True:
        await RisingEdge(dut.clk_i)
        if int(dut.mem_rsp_valid_o.value):
            result = (
                int(dut.mem_rsp_data_o.value),
                int(dut.mem_rsp_error_o.value),
            )
            break
    return result


@cocotb.test()
async def serializes_word_reads_writes_and_masks(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    dut.rst_n_i.value = 0
    dut.mem_req_valid_i.value = 0
    dut.mem_req_write_i.value = 0
    dut.mem_req_address_i.value = 0
    dut.mem_req_data_i.value = 0
    dut.mem_req_mask_i.value = 0
    dut.mem_rsp_ready_i.value = 1
    dut.recv_ready_i.value = 1
    dut.send_valid_i.value = 0
    dut.send_header_i.value = 0
    dut.send_data_i.value = 0
    dut.send_vc_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    await RisingEdge(dut.clk_i)

    _, error = await memory_request(dut, True, 4, 0x11223344, 0xF)
    assert error == 0
    value, error = await memory_request(dut, False, 4)
    assert error == 0
    assert value == 0x11223344

    _, error = await memory_request(dut, True, 4, 0xAABBCCDD, 0b0100)
    assert error == 0
    value, error = await memory_request(dut, False, 4)
    assert error == 0
    assert value == 0x11BB3344

    _, error = await memory_request(dut, False, 1024)
    assert error == 1
