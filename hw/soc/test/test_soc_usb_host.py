"""Project-owned USB full-speed host model for integrated SoC pad testing."""
# Wire-level plan: reset/enumerate -> control descriptors/configuration ->
# bulk OUT DATA0/duplicate/DATA1 -> USB RX FIFO -> host-UART/mesh reads;
# UART/mesh writes -> USB TX FIFO -> bulk IN data/toggle/CRC checks. A second
# default-parameter SoC is observed concurrently and must stay unattached.

import json
import os
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer, with_timeout


USB_CLK_PERIOD_PS = 20_833
USB_CYCLES_PER_BIT = 4
SYS_CLK_PERIOD_NS = 25

J = (1, 0)
K = (0, 1)
SE0 = (0, 0)

PID_OUT = 0xE1
PID_IN = 0x69
PID_SETUP = 0x2D
PID_DATA0 = 0xC3
PID_DATA1 = 0x4B
PID_ACK = 0xD2
PID_STALL = 0x1E
PID_NAK = 0x5A
PID_SOF = 0xA5

USB_MMIO_BASE = 0x40002000
USB_ENDPOINT_ID = 5
HOST_UART_BIT_TIME_NS = 500


def _bits_lsb(value, width):
    return [(value >> bit) & 1 for bit in range(width)]


def _crc5_token(data11):
    """USB token CRC5, returned in the order transmitted on the wire."""
    crc = 0x1F
    for bit_index in range(11):
        feedback = ((crc >> 4) & 1) ^ ((data11 >> bit_index) & 1)
        crc = (crc << 1) & 0x1F
        if feedback:
            crc ^= 0x05
    crc ^= 0x1F
    reversed_crc = 0
    for bit_index in range(5):
        reversed_crc |= ((crc >> bit_index) & 1) << (4 - bit_index)
    return reversed_crc


def _crc16_usb(data):
    """USB DATA CRC16 bytes in on-wire order."""
    crc = 0xFFFF
    for byte in data:
        for bit_index in range(8):
            feedback = (crc & 1) ^ ((byte >> bit_index) & 1)
            crc >>= 1
            if feedback:
                crc ^= 0xA001
    crc ^= 0xFFFF
    return bytes((crc & 0xFF, (crc >> 8) & 0xFF))


def _packet_body_bytes(pid, payload=b"", with_crc16=False):
    body = bytearray((pid,))
    body.extend(payload)
    if with_crc16:
        body.extend(_crc16_usb(payload))
    return bytes(body)


def _stuff_packet_bits(body):
    bits = []
    ones = 0
    for byte in body:
        for bit in _bits_lsb(byte, 8):
            bits.append(bit)
            if bit:
                ones += 1
                if ones == 6:
                    bits.append(0)
                    ones = 0
            else:
                ones = 0
    return bits


def _wire_states(body):
    # SYNC is 00000001 LSB first and is excluded from bit stuffing.
    bits = [0] * 7 + [1] + _stuff_packet_bits(body)
    state = J
    states = []
    for bit in bits:
        if bit == 0:
            state = K if state == J else J
        states.append(state)
    states.extend((SE0, SE0, J))
    return states


def _unstuff(bits):
    result = []
    ones = 0
    index = 0
    while index < len(bits):
        bit = bits[index]
        result.append(bit)
        index += 1
        if bit:
            ones += 1
            if ones == 6:
                if index >= len(bits) or bits[index] != 0:
                    return None
                index += 1
                ones = 0
        else:
            ones = 0
    return result


def _bytes_from_bits(bits):
    if len(bits) % 8:
        return None
    return bytes(
        sum(bits[offset + bit] << bit for bit in range(8))
        for offset in range(0, len(bits), 8)
    )


def _decode_device_packet(samples):
    """Recover one NRZI packet from 4x oversampled DUT pad states."""
    sync = [0] * 7 + [1]
    candidates = []
    for phase in range(USB_CYCLES_PER_BIT):
        line_samples = samples[phase::USB_CYCLES_PER_BIT]
        decoded = []
        previous = J
        for line in line_samples:
            if line == SE0:
                break
            if line not in (J, K):
                continue
            decoded.append(1 if line == previous else 0)
            previous = line

        for start in range(max(0, len(decoded) - 7)):
            if decoded[start : start + 8] != sync:
                continue
            body_bits = _unstuff(decoded[start + 8 :])
            if body_bits is None:
                continue
            body = _bytes_from_bits(body_bits)
            if body and (body[0] & 0x0F) == ((~(body[0] >> 4)) & 0x0F):
                candidates.append(body)
    if not candidates:
        raise AssertionError(
            f"could not decode DUT USB packet from {len(samples)} pad samples"
        )

    # Packet phases can overlap at the boundary; equivalent valid decodes are
    # expected. Prefer the shortest one to exclude any tail sampling artifact.
    return min(candidates, key=len)


class UsbFullSpeedHost:
    """Digital USB host emitting and checking real full-speed wire packets."""

    def __init__(self, dut):
        self.dut = dut

    async def _drive_state(self, state, drive=True):
        await FallingEdge(self.dut.usb_clk_48m_i)
        self.dut.host_drive_oe_i.value = int(drive)
        self.dut.host_dp_i.value = state[0]
        self.dut.host_dn_i.value = state[1]
        for _ in range(USB_CYCLES_PER_BIT):
            await RisingEdge(self.dut.usb_clk_48m_i)

    async def idle(self, bit_count):
        for _ in range(bit_count):
            await self._drive_state(J, drive=False)

    async def send_body(self, body):
        for state in _wire_states(body):
            await self._drive_state(state, drive=True)
        # Host EOP recovery is the final J bit in _wire_states. Release after
        # it so the DUT can own the resolved pads for its response.
        await FallingEdge(self.dut.usb_clk_48m_i)
        self.dut.host_drive_oe_i.value = 0
        self.dut.host_dp_i.value = 1
        self.dut.host_dn_i.value = 0

    async def send_handshake(self, pid):
        await self.send_body(_packet_body_bytes(pid))

    async def send_token(self, pid, address, endpoint=0):
        token = (address & 0x7F) | ((endpoint & 0xF) << 7)
        token |= _crc5_token(token) << 11
        await self.send_body(_packet_body_bytes(pid, token.to_bytes(2, "little")))

    async def send_sof(self, frame_number):
        token = frame_number & 0x7FF
        token |= _crc5_token(token) << 11
        await self.send_body(
            _packet_body_bytes(PID_SOF, token.to_bytes(2, "little"))
        )

    async def send_data(self, pid, payload):
        await self.send_body(
            _packet_body_bytes(pid, bytes(payload), with_crc16=True)
        )

    async def receive_packet(self, timeout_cycles=5000):
        samples = []
        started = False
        for _ in range(timeout_cycles):
            await RisingEdge(self.dut.usb_clk_48m_i)
            await Timer(1, unit="ps")
            output_enable = int(self.dut.lab_pad_oe_o.value)
            if (output_enable & (1 << 6)) and (output_enable & (1 << 7)):
                started = True
                pad_value = int(self.dut.lab_pad_o.value)
                samples.append(
                    (1 if pad_value & (1 << 6) else 0,
                     1 if pad_value & (1 << 7) else 0)
                )
            elif started:
                break
        if not samples:
            return None
        packet = _decode_device_packet(samples)
        pid_byte = packet[0]
        pid = pid_byte & 0x0F
        assert pid_byte >> 4 == ((~pid) & 0x0F), (
            f"bad DUT PID complement 0x{pid_byte:02x}"
        )
        if pid in (0x3, 0xB):
            assert len(packet) >= 3, f"short DUT DATA packet: {packet.hex()}"
            payload = packet[1:-2]
            received_crc = packet[-2:]
            expected_crc = _crc16_usb(payload)
            assert received_crc == expected_crc, (
                f"bad DUT DATA CRC16: got {received_crc.hex()}, "
                f"expected {expected_crc.hex()}"
            )
            return pid_byte, payload
        assert len(packet) == 1, (
            f"handshake PID 0x{pid_byte:02x} had extra bytes: {packet.hex()}"
        )
        return pid_byte, b""

    async def expect_handshake(self, expected_pid, context):
        packet = await self.receive_packet()
        assert packet is not None, f"missing USB handshake after {context}"
        assert packet == (expected_pid, b""), (
            f"{context}: expected PID 0x{expected_pid:02x}, got {packet}"
        )

    async def setup_request(self, address, request):
        await self.send_token(PID_SETUP, address, 0)
        await self.idle(2)
        await self.send_data(PID_DATA0, request)
        await self.expect_handshake(PID_ACK, "SETUP data stage")
        await self.idle(2)

    async def control_read(self, address, request, requested_length):
        await self.setup_request(address, request)
        response = bytearray()
        expected_pid = PID_DATA1
        while len(response) < requested_length:
            await self.send_token(PID_IN, address, 0)
            packet = await self.receive_packet()
            assert packet is not None, "control IN returned no response"
            pid_byte, payload = packet
            if pid_byte in (PID_STALL, PID_NAK):
                raise AssertionError(
                    f"control IN stalled/naked (PID 0x{pid_byte:02x})"
                )
            assert pid_byte == expected_pid, (
                f"control IN toggle: expected 0x{expected_pid:02x}, "
                f"got 0x{pid_byte:02x}"
            )
            response.extend(payload)
            await self.idle(2)
            await self.send_handshake(PID_ACK)
            expected_pid = PID_DATA0 if expected_pid == PID_DATA1 else PID_DATA1
            if len(payload) < 8:
                break
            await self.idle(2)

        assert len(response) <= requested_length, (
            f"control read returned {len(response)} bytes for "
            f"wLength={requested_length}"
        )
        await self.idle(2)
        await self.send_token(PID_OUT, address, 0)
        await self.idle(2)
        await self.send_data(PID_DATA1, b"")
        await self.expect_handshake(PID_ACK, "control read status OUT")
        await self.idle(2)
        return bytes(response)

    async def control_write_no_data(self, address, request):
        await self.setup_request(address, request)
        await self.send_token(PID_IN, address, 0)
        packet = await self.receive_packet()
        assert packet == (PID_DATA1, b""), (
            f"control write status IN expected DATA1 ZLP, got {packet}"
        )
        await self.idle(2)
        await self.send_handshake(PID_ACK)
        await self.idle(3)

    async def unsupported_string_stalls(self, address):
        request = bytes((0x80, 0x06, 0x01, 0x03, 0x09, 0x04, 0x0A, 0x00))
        await self.send_token(PID_SETUP, address, 0)
        await self.idle(2)
        await self.send_data(PID_DATA0, request)
        await self.expect_handshake(PID_ACK, "unsupported string SETUP")
        await self.idle(2)
        await self.send_token(PID_IN, address, 0)
        await self.expect_handshake(PID_STALL, "unsupported string descriptor")
        await self.idle(2)

    async def bulk_out(self, address, endpoint, data_pid, payload):
        await self.send_token(PID_OUT, address, endpoint)
        await self.idle(2)
        await self.send_data(data_pid, payload)
        await self.expect_handshake(PID_ACK, "bulk OUT data stage")
        await self.idle(2)

    async def bulk_in(
        self,
        address,
        endpoint,
        expected_pid=None,
        max_attempts=24,
        retry_nak=True,
    ):
        nak_count = 0
        for attempt in range(max_attempts):
            await self.idle(2)
            await self.send_token(PID_IN, address, endpoint)
            packet = await self.receive_packet()
            assert packet is not None, (
                f"bulk IN endpoint 0x{endpoint:02x} gave no response "
                f"on attempt {attempt + 1}"
            )
            pid_byte, payload = packet
            if pid_byte == PID_NAK:
                nak_count += 1
                if not retry_nak:
                    return payload, pid_byte, nak_count
                await self.idle(2)
                if nak_count % 4 == 0:
                    await self.send_sof(nak_count // 4)
                    await self.idle(2)
                continue
            if pid_byte == PID_STALL:
                raise AssertionError(
                    f"bulk IN endpoint 0x{endpoint:02x} returned STALL"
                )
            if expected_pid is not None:
                assert pid_byte == expected_pid, (
                    f"bulk IN toggle: expected PID 0x{expected_pid:02x}, "
                    f"got 0x{pid_byte:02x}"
                )
            await self.idle(2)
            await self.send_handshake(PID_ACK)
            await self.idle(2)
            return payload, pid_byte, nak_count
        raise AssertionError(
            f"bulk IN endpoint 0x{endpoint:02x} exhausted {max_attempts} "
            f"attempts with {nak_count} NAK responses"
        )


def _host_debug_crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            else:
                crc = (crc << 1) & 0xFFFF
    return crc


def _host_debug_frame(operation, destination, tag, address, data=0, mask=0xF):
    frame = bytearray((0xA5, 0x5A, operation, destination, tag))
    frame.extend(address.to_bytes(4, "little"))
    frame.extend(data.to_bytes(4, "little"))
    frame.append(mask & 0xF)
    frame.extend(_host_debug_crc16(frame).to_bytes(2, "little"))
    assert len(frame) == 16
    return bytes(frame)


async def _send_host_uart_frame(dut, frame):
    dut.host_uart_rx_i.value = 1
    for byte in frame:
        dut.host_uart_rx_i.value = 0
        await Timer(HOST_UART_BIT_TIME_NS, unit="ns")
        for bit in range(8):
            dut.host_uart_rx_i.value = (byte >> bit) & 1
            await Timer(HOST_UART_BIT_TIME_NS, unit="ns")
        dut.host_uart_rx_i.value = 1
        await Timer(HOST_UART_BIT_TIME_NS, unit="ns")


async def _receive_host_uart_frame(dut):
    uart_tx = dut.host_uart_tx_o
    await with_timeout(FallingEdge(uart_tx), 100, timeout_unit="us")
    frame = bytearray()
    for byte_index in range(16):
        await Timer(750, unit="ns")
        value = 0
        for bit in range(8):
            value |= int(uart_tx.value) << bit
            await Timer(HOST_UART_BIT_TIME_NS, unit="ns")
        assert int(uart_tx.value) == 1, (
            f"host UART stop bit low at response byte {byte_index}"
        )
        frame.append(value)
        if byte_index != 15:
            await FallingEdge(uart_tx)
    return bytes(frame)


class HostUartMmio:
    """Issue real host-debug UART transactions through the production mesh."""

    def __init__(self, dut):
        self.dut = dut
        self.next_tag = 0x40

    async def transact(self, operation, address, data=0):
        tag = self.next_tag
        self.next_tag = (self.next_tag + 1) & 0xFF
        response_task = cocotb.start_soon(_receive_host_uart_frame(self.dut))
        await _send_host_uart_frame(
            self.dut,
            _host_debug_frame(
                operation, USB_ENDPOINT_ID, tag, address, data
            ),
        )
        response = await response_task
        assert response[:2] == b"\xA5\x5A"
        assert response[2] == 0x80, (
            f"host UART MMIO op {operation} address 0x{address:08x} "
            f"returned status 0x{response[2]:02x}"
        )
        assert response[3] == USB_ENDPOINT_ID
        assert response[4] == tag
        assert int.from_bytes(response[5:9], "little") == address
        assert int.from_bytes(response[14:16], "little") == (
            _host_debug_crc16(response[:14])
        ), "host UART response CRC mismatch"
        return int.from_bytes(response[9:13], "little")

    async def read(self, address):
        return await self.transact(0x01, address)

    async def write(self, address, data):
        await self.transact(0x02, address, data)


def _bulk_endpoints_from_configuration(configuration):
    bulk_in = []
    bulk_out = []
    offset = 0
    while offset + 2 <= len(configuration):
        length = configuration[offset]
        assert length >= 2 and offset + length <= len(configuration), (
            f"malformed configuration descriptor at offset {offset}"
        )
        descriptor_type = configuration[offset + 1]
        if descriptor_type == 5 and length >= 7:
            endpoint_address = configuration[offset + 2]
            attributes = configuration[offset + 3]
            max_packet_size = int.from_bytes(
                configuration[offset + 4 : offset + 6], "little"
            )
            if (attributes & 0x3) == 0x2:
                endpoint = (endpoint_address, max_packet_size)
                if endpoint_address & 0x80:
                    bulk_in.append(endpoint)
                else:
                    bulk_out.append(endpoint)
        offset += length
    assert len(bulk_in) == 1 and len(bulk_out) == 1, (
        f"expected one CDC bulk IN/OUT endpoint, got "
        f"IN={bulk_in!r}, OUT={bulk_out!r}"
    )
    return bulk_out[0], bulk_in[0]


def _setup_packet(request_type, request, value, index, length):
    return bytes(
        (
            request_type,
            request,
            value & 0xFF,
            (value >> 8) & 0xFF,
            index & 0xFF,
            (index >> 8) & 0xFF,
            length & 0xFF,
            (length >> 8) & 0xFF,
        )
    )


def _check_default_disabled(dut):
    default_pad = int(dut.default_pad_o.value)
    default_oe = int(dut.default_pad_oe_o.value)
    assert ((default_pad >> 8) & 1) == 0, "default SoC unexpectedly pulled up D+"
    assert ((default_oe >> 6) & 0x3) == 0, "default SoC drove USB data pads"
    assert int(dut.default_usb_configured_o.value) == 0


@cocotb.test()
async def enumerates_integrated_usb_and_keeps_default_attachment_disabled(dut):
    dut.clk_i.value = 0
    dut.usb_clk_48m_i.value = 0
    dut.rst_n_i.value = 0
    dut.vbus_present_i.value = 0
    dut.host_uart_rx_i.value = 1
    dut.host_drive_oe_i.value = 0
    dut.host_dp_i.value = 1
    dut.host_dn_i.value = 0

    cocotb.start_soon(Clock(dut.clk_i, SYS_CLK_PERIOD_NS, unit="ns").start())
    cocotb.start_soon(
        Clock(dut.usb_clk_48m_i, USB_CLK_PERIOD_PS, unit="ps").start()
    )
    await Timer(1, unit="us")
    dut.rst_n_i.value = 1
    dut.vbus_present_i.value = 1

    await with_timeout(
        RisingEdge(dut.usb_dp_pullup_o), 17, timeout_unit="ms"
    )
    assert int(dut.lab_pad_oe_o.value) & (1 << 8), (
        "integrated lab-enabled SoC did not expose its pull-up pad"
    )
    _check_default_disabled(dut)

    host = UsbFullSpeedHost(dut)

    # USB full-speed reset is SE0 for at least 10 ms. The host model drives
    # this through the same integrated pad feedback used for packet traffic.
    await host._drive_state(SE0, drive=True)
    await ClockCycles(dut.usb_clk_48m_i, 480_000)
    await host._drive_state(J, drive=False)
    await host.idle(4)

    device_descriptor = await host.control_read(
        0,
        _setup_packet(0x80, 0x06, 0x0100, 0, 18),
        18,
    )
    assert len(device_descriptor) == 18
    assert device_descriptor[0:2] == bytes((18, 1))
    assert device_descriptor[8:12] == bytes((0xFF, 0xFF, 0x01, 0x00)), (
        f"unexpected lab USB VID/PID: {device_descriptor[8:12].hex()}"
    )
    assert device_descriptor[7] == 8, "unexpected EP0 max packet size"

    await host.control_write_no_data(
        0, _setup_packet(0x00, 0x05, 5, 0, 0)
    )

    config_header = await host.control_read(
        5,
        _setup_packet(0x80, 0x06, 0x0200, 0, 9),
        9,
    )
    assert len(config_header) == 9
    assert config_header[0:2] == bytes((9, 2))
    config_length = config_header[2] | (config_header[3] << 8)
    assert config_length >= 9, f"invalid configuration total length {config_length}"

    config_descriptor = await host.control_read(
        5,
        _setup_packet(0x80, 0x06, 0x0200, 0, config_length),
        config_length,
    )
    assert len(config_descriptor) == config_length
    assert config_descriptor[0:2] == bytes((9, 2))
    assert config_descriptor[2] | (config_descriptor[3] << 8) == config_length
    assert config_descriptor[4] == 2, "CDC configuration should expose two interfaces"
    assert any(
        config_descriptor[index : index + 2] == bytes((7, 5))
        for index in range(len(config_descriptor) - 1)
    ), "configuration descriptor has no endpoint descriptor"
    bulk_out_endpoint, bulk_in_endpoint = (
        _bulk_endpoints_from_configuration(config_descriptor)
    )

    await host.control_write_no_data(
        5, _setup_packet(0x00, 0x09, 1, 0, 0)
    )

    current_configuration = await host.control_read(
        5,
        _setup_packet(0x80, 0x08, 0, 0, 1),
        1,
    )
    assert current_configuration == b"\x01", (
        f"GET_CONFIGURATION returned {current_configuration.hex()}"
    )
    assert int(dut.lab_usb_configured_o.value) == 1, (
        "GET_CONFIGURATION returned one but the integrated configured flag "
        "did not update"
    )

    await host.unsupported_string_stalls(5)
    assert int(dut.lab_usb_configured_o.value) == 1
    _check_default_disabled(dut)

    # OUT DATA0, a duplicate DATA0, then DATA1 prove the actual endpoint toggle
    # behavior. The duplicate must be ACKed but must not enter the app FIFO.
    out_address, out_max_packet = bulk_out_endpoint
    in_address, in_max_packet = bulk_in_endpoint
    out_endpoint = out_address & 0x0F
    in_endpoint = in_address & 0x0F
    assert out_max_packet >= 3 and in_max_packet >= 4
    await host.bulk_out(5, out_endpoint, PID_DATA0, b"\x12\x34\x56")
    await host.bulk_out(5, out_endpoint, PID_DATA0, b"\xEE\xDD\xCC")
    await host.bulk_out(5, out_endpoint, PID_DATA1, b"\x78\x9A\xBC")

    mmio = HostUartMmio(dut)
    rx_count = None
    for _ in range(12):
        status = await mmio.read(USB_MMIO_BASE)
        rx_count = (status >> 6) & 0x1F
        if rx_count >= 6:
            break
    assert rx_count == 6, (
        f"USB OUT bytes did not reach USB MMIO through the host UART/mesh: "
        f"RX FIFO count={rx_count}"
    )
    received_usb_bytes = [
        await mmio.read(USB_MMIO_BASE + 4) for _ in range(6)
    ]
    assert received_usb_bytes == [0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC], (
        "USB OUT payload ordering/exactly-once mismatch through host UART "
        f"and mesh: {[hex(value) for value in received_usb_bytes]}"
    )
    empty_status = await mmio.read(USB_MMIO_BASE)
    assert empty_status & 1, (
        f"USB RX FIFO retained unexpected/duplicate bytes: status=0x{empty_status:08x}"
    )

    # Reverse direction: host UART writes populate the USB app TX FIFO through
    # the mesh; real IN transactions must return the queued bytes with toggles.
    first_tx = b"\xA1"
    second_tx = b"\x5E\x6F\x70\x81"
    async def delayed_first_write():
        # Keep the application FIFO empty for initial IN polls so the host
        # exercises bounded NAK retry and periodic SOF scheduling.
        await Timer(20, unit="us")
        await mmio.write(USB_MMIO_BASE + 8, first_tx[0])

    first_write_task = cocotb.start_soon(delayed_first_write())
    first_in, first_pid, first_naks = await host.bulk_in(
        5, in_endpoint, expected_pid=PID_DATA0, max_attempts=48
    )
    await first_write_task
    assert first_in == first_tx, (
        f"USB IN DATA0 payload mismatch: {first_in.hex()} != {first_tx.hex()}"
    )
    assert first_naks >= 4, (
        "concurrent host-UART MMIO write did not exercise NAK retry and SOF "
        "scheduling"
    )

    empty_in, empty_pid, _ = await host.bulk_in(
        5, in_endpoint, expected_pid=None, max_attempts=1, retry_nak=False
    )
    assert empty_pid == PID_NAK and empty_in == b"", (
        f"empty CDC bulk IN should NAK, got PID 0x{empty_pid:02x} "
        f"payload={empty_in.hex()}"
    )

    for value in second_tx:
        await mmio.write(USB_MMIO_BASE + 8, value)
    second_in, second_pid, second_naks = await host.bulk_in(
        5, in_endpoint, expected_pid=PID_DATA1
    )
    assert second_in == second_tx, (
        f"USB IN DATA1 payload mismatch: {second_in.hex()} != {second_tx.hex()}"
    )
    dut._log.info(
        "USB bulk endpoints parsed from configuration: OUT=0x%02x IN=0x%02x",
        out_address,
        in_address,
    )
    dut._log.info(
        "USB OUT DATA0/duplicate DATA0/DATA1 ACKed; host-UART/mesh MMIO "
        "RX bytes=%s",
        bytes(received_usb_bytes).hex(),
    )
    dut._log.info(
        "USB IN host-UART/mesh MMIO payloads: DATA0=%s (NAK retries=%d, "
        "SOFs=%d), empty endpoint=NAK, DATA1=%s (NAK retries=%d); "
        "DATA CRC16 checked",
        first_in.hex(),
        first_naks,
        first_naks // 4,
        second_in.hex(),
        second_naks,
    )
    filename = os.environ.get("USB_SOC_COVERAGE_FILE")
    if filename:
        Path(filename).write_text(json.dumps({
            "enumerates_integrated_usb_and_keeps_default_attachment_disabled":
                ["S01.real-soc-usb-cdc-boundary"]
        }, sort_keys=True))
