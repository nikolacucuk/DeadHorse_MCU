"""Four-phase request/response, reset-abort, and bundled-data checks."""
# Request: req high + stable bundle -> clocked valid/ready -> native ack high/low.
# Response: clocked valid/ready -> native response req/ack high/low -> idle.
# The second transaction is reset while its native response is outstanding.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer


async def reset_bridge(dut):
    dut.native_request_req_i.value = 0
    dut.native_request_operation_i.value = 0
    dut.native_request_address_i.value = 0
    dut.native_request_data_i.value = 0
    dut.native_request_mask_i.value = 0
    dut.native_response_ack_i.value = 0
    dut.rv_request_ready_i.value = 0
    dut.rv_response_valid_i.value = 0
    dut.rv_response_data_i.value = 0
    dut.rv_response_error_i.value = 0
    dut.rst_n_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    for _ in range(4):
        await RisingEdge(dut.clk_i)


async def wait_high(signal, dut, limit=20):
    for _ in range(limit):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(signal.value):
            return
    raise AssertionError(f"{signal._name} did not assert")


@cocotb.test()
async def four_phase_holds_payload_and_cancels_outstanding_response_on_reset(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())
    await reset_bridge(dut)

    request = (2, 0x10000024, 0x89ABCDEF, 0x5)
    await FallingEdge(dut.clk_i)
    dut.native_request_operation_i.value = request[0]
    dut.native_request_address_i.value = request[1]
    dut.native_request_data_i.value = request[2]
    dut.native_request_mask_i.value = request[3]
    dut.native_request_req_i.value = 1

    await wait_high(dut.rv_request_valid_o, dut)
    for _ in range(8):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.rv_request_valid_o.value) == 1
        assert int(dut.native_request_ack_o.value) == 0
        assert (
            int(dut.rv_request_operation_o.value),
            int(dut.rv_request_address_o.value),
            int(dut.rv_request_data_o.value),
            int(dut.rv_request_mask_o.value),
        ) == request

    # Accept once, then complete the request-side four-phase return-to-zero.
    dut.rv_request_ready_i.value = 1
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.native_request_ack_o.value) == 1
    assert int(dut.rv_request_valid_o.value) == 0
    dut.native_request_req_i.value = 0
    dut.rv_request_ready_i.value = 0
    for _ in range(8):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.native_request_ack_o.value) == 0:
            break
    assert int(dut.native_request_ack_o.value) == 0

    # The response is captured once and remains stable until ack returns low.
    response = (0x76543210, 1)
    dut.rv_response_data_i.value = response[0]
    dut.rv_response_error_i.value = response[1]
    dut.rv_response_valid_i.value = 1
    await wait_high(dut.rv_response_ready_o, dut)
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.rv_response_ready_o.value) == 0
    dut.rv_response_valid_i.value = 0
    await wait_high(dut.native_response_req_o, dut)

    for _ in range(8):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.native_response_req_o.value) == 1
        assert int(dut.native_response_data_o.value) == response[0]
        assert int(dut.native_response_error_o.value) == response[1]

    dut.native_response_ack_i.value = 1
    for _ in range(5):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.native_response_data_o.value) == response[0]
        if int(dut.native_response_req_o.value) == 0:
            break
    assert int(dut.native_response_req_o.value) == 0
    dut.native_response_ack_i.value = 0
    # The response request must drop after the synchronized ack returns low.
    for _ in range(4):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.native_response_req_o.value) == 0:
            break
    assert int(dut.native_response_req_o.value) == 0
    assert int(dut.rv_response_ready_o.value) == 0

    # Start another transaction, accept its response, then reset before the
    # native side acknowledges. Reset must cancel—not replay—the old response.
    await FallingEdge(dut.clk_i)
    dut.native_request_operation_i.value = 0
    dut.native_request_address_i.value = 0x00000040
    dut.native_request_data_i.value = 0
    dut.native_request_mask_i.value = 0xF
    dut.native_request_req_i.value = 1
    await wait_high(dut.rv_request_valid_o, dut)
    dut.rv_request_ready_i.value = 1
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    assert int(dut.native_request_ack_o.value) == 1
    dut.native_request_req_i.value = 0
    dut.rv_request_ready_i.value = 0
    for _ in range(8):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        if int(dut.native_request_ack_o.value) == 0:
            break
    dut.rv_response_data_i.value = 0xDEADBEEF
    dut.rv_response_error_i.value = 0
    dut.rv_response_valid_i.value = 1
    await wait_high(dut.rv_response_ready_o, dut)
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")
    dut.rv_response_valid_i.value = 0
    await wait_high(dut.native_response_req_o, dut)
    assert int(dut.native_response_data_o.value) == 0xDEADBEEF

    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.native_request_ack_o.value) == 0
    assert int(dut.rv_request_valid_o.value) == 0
    assert int(dut.rv_response_ready_o.value) == 0
    assert int(dut.native_response_req_o.value) == 0
    assert int(dut.native_response_data_o.value) == 0
    dut.native_response_ack_i.value = 0
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    for _ in range(10):
        await RisingEdge(dut.clk_i)
        await Timer(1, unit="ns")
        assert int(dut.native_response_req_o.value) == 0
        assert int(dut.rv_request_valid_o.value) == 0
