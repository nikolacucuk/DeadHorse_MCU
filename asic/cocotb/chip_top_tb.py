# SPDX-FileCopyrightText: © 2025 Project Template Contributors
# SPDX-License-Identifier: Apache-2.0

"""ASIC SoC pad-safety and executable SPI-NOR boot integration tests.

The RTL test instantiates the actual Ibex, ROM, two macro-backed SRAM banks,
SPI master, UART IP, USB CDC device and MMIO/pad wiring. It does not establish
USB electrical compliance or physical sign-off. GL=1 only targets a saved
placed-pad netlist and is not the maintained functional boot regression.
"""

import os
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import (
    RisingEdge,
    Timer,
    ValueChange,
    ClockCycles,
    with_timeout,
)
from cocotb_tools.runner import get_runner

sim = os.getenv("SIM", "verilator")
gl = os.getenv("GL", "").lower() in {"1", "true", "yes"}
pdk_root = os.getenv("PDK_ROOT", Path(__file__).resolve().parent / "../gf180mcu")
pdk = os.getenv("PDK", "gf180mcuD")
scl = os.getenv("SCL", "gf180mcu_fd_sc_mcu7t5v0")
pad = os.getenv("PAD", "gf180mcu_fd_io")
sram = os.getenv("SRAM", "gf180mcu_ocd_ip_sram")
slot = os.getenv("SLOT", "1x1")
USB_CLK_HALF_PERIOD_NS = 10.417  # 48 MHz rounded to the simulator's 1 ps precision.

# The core-only path avoids full PDK pad models; gate-level mode exercises the
# full chip_top pad ring from the saved powered netlist.
hdl_toplevel = "chip_top" if gl else "chip_core"

async def set_defaults(dut):
    if gl:
        dut.input_PAD.value = 0
    else:
        dut.input_in.value = 0
        dut.bidir_in.value = 0

async def enable_power(dut):
    dut.VDD.value = 1
    dut.VSS.value = 0
    dut.DVDD.value = 1
    dut.DVSS.value = 0

async def start_clock(clock, freq=10):
    """Start the clock @ freq MHz"""
    c = Clock(clock, 1 / freq * 1000, "ns")
    cocotb.start_soon(c.start())


async def reset(reset, active_low=True, time_ns=1000):
    """Reset dut"""
    cocotb.log.info("Reset asserted...")

    reset.value = not active_low
    await Timer(time_ns, "ns")
    reset.value = active_low

    cocotb.log.info("Reset deasserted.")


async def start_up(dut):
    """Startup sequence"""
    await set_defaults(dut)
    if gl:
        await enable_power(dut)
    await start_clock(dut.clk_PAD if gl else dut.clk)
    await reset(dut.rst_n_PAD if gl else dut.rst_n)


@cocotb.test()
async def test_reset_pad_levels_and_gpio_idle(dut):
    if gl:
        return
    dut.clk.value = 0
    dut.rst_n.value = 0
    dut.input_in.value = 0b10  # UART RX idle high; VBUS absent.
    dut.bidir_in.value = 1 << 4  # SPI MISO idle high.
    await start_clock(dut.clk, 10)
    await Timer(250, "ns")

    pad_out = int(dut.bidir_out.value)
    pad_oe = int(dut.bidir_oe.value)
    assert ((pad_out >> 0) & 1) == 1  # UART idle mark.
    assert ((pad_out >> 1) & 1) == 0  # SPI mode-0 clock idle.
    assert ((pad_out >> 2) & 1) == 1  # Flash deselected during reset.
    assert ((pad_out >> 3) & 1) == 1  # MOSI idle high.
    assert ((pad_out >> 5) & 1) == 1  # WP# inactive high.
    assert ((pad_out >> 6) & 1) == 1  # HOLD# inactive high.
    assert ((pad_oe >> 7) & 0b11) == 0  # USB TX must be released without VBUS.
    assert ((pad_out >> 9) & 1) == 0  # External D+ pull-up disabled.
    assert (pad_oe & sum(1 << bit for bit in (0, 1, 2, 3, 5, 6, 9))) == sum(
        1 << bit for bit in (0, 1, 2, 3, 5, 6, 9)
    )
    assert ((pad_oe >> 10) & ((1 << 30) - 1)) == 0
    assert int(dut.input_pu.value) == 0
    assert int(dut.input_pd.value) == 0
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 8)


def _rv_lui(rd, imm20):
    return (imm20 << 12) | (rd << 7) | 0x37


def _rv_addi(rd, rs1, imm12):
    return ((imm12 & 0xFFF) << 20) | (rs1 << 15) | (rd << 7) | 0x13


def _rv_sw(rs2, rs1, imm12):
    imm = imm12 & 0xFFF
    return (
        (((imm >> 5) & 0x7F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (2 << 12)
        | ((imm & 0x1F) << 7)
        | 0x23
    )


def _rv_lw(rd, rs1, imm12):
    return (
        ((imm12 & 0xFFF) << 20)
        | (rs1 << 15)
        | (2 << 12)
        | (rd << 7)
        | 0x03
    )


def _rv_beq(rs1, rs2, imm13):
    imm = imm13 & 0x1FFF
    return (
        (((imm >> 12) & 1) << 31)
        | (((imm >> 5) & 0x3F) << 25)
        | (rs2 << 20)
        | (rs1 << 15)
        | (((imm >> 1) & 0xF) << 8)
        | (((imm >> 11) & 1) << 7)
        | 0x63
    )


def _rv_csrrw(rd, rs1, csr):
    return (csr << 20) | (rs1 << 15) | (1 << 12) | (rd << 7) | 0x73


def _bus_bit(signal, index):
    return (int(signal.value) >> index) & 1


async def _bus_edge(signal, index, rising):
    await _bus_edge_any(signal, (index, int(rising)))


async def _bus_edge_any(signal, *edges):
    levels = {index: _bus_bit(signal, index) for index, _ in edges}
    while True:
        await ValueChange(signal)
        for index, target in edges:
            next_level = _bus_bit(signal, index)
            if next_level != levels[index]:
                levels[index] = next_level
                if next_level == target:
                    return


async def _spi_edge(signal, sclk_rising):
    await _bus_edge_any(signal, (1, int(sclk_rising)), (2, 1))


async def _spi_nor_model(dut, image, transactions):
    """Mode-0, single-I/O NOR model responding to the real 0x03 pin traffic."""
    bidir_out = dut.bidir_out
    miso_value = 1 << 4
    dut.bidir_in.value = miso_value

    while True:
        await _bus_edge(bidir_out, 2, rising=False)
        command = []
        tx_byte = 0
        tx_bit_count = 0
        data_phase = False
        data_offset = 0
        data_bit_count = 0

        while _bus_bit(bidir_out, 2) == 0:
            await _spi_edge(bidir_out, sclk_rising=True)
            if _bus_bit(bidir_out, 2) != 0:
                break

            if not data_phase:
                tx_byte = ((tx_byte << 1) | _bus_bit(bidir_out, 3)) & 0xFF
                tx_bit_count += 1
                if tx_bit_count == 8:
                    command.append(tx_byte)
                    tx_byte = 0
                    tx_bit_count = 0
                    if len(command) == 4:
                        assert command == [0x03, 0x00, 0x00, 0x00]
                        data_phase = True
            else:
                data_bit_count += 1
                if data_bit_count == 8:
                    data_bit_count = 0
                    data_offset += 1

            await _spi_edge(bidir_out, sclk_rising=False)
            if _bus_bit(bidir_out, 2) != 0:
                break
            if data_phase and data_offset < len(image):
                byte = image[data_offset]
                miso_value = ((byte >> (7 - data_bit_count)) & 1) << 4
            else:
                miso_value = 1 << 4
            dut.bidir_in.value = miso_value

        transactions.append(tuple(command))
        dut.bidir_in.value = 1 << 4


async def _capture_uart_bytes(tx_bus, tx_bit, byte_count):
    """Decode 8N1 at the configured 2 Mbaud from the physical UART pin."""
    captured = bytearray()
    for _ in range(byte_count):
        await _bus_edge(tx_bus, tx_bit, rising=False)
        await Timer(750, "ns")  # center of data bit zero after the start bit.
        value = 0
        for data_bit_index in range(8):
            value |= _bus_bit(tx_bus, tx_bit) << data_bit_index
            await Timer(500, "ns")
        assert _bus_bit(tx_bus, tx_bit) == 1, "UART stop bit must be high"
        captured.append(value)
    return bytes(captured)


@cocotb.test()
async def test_raw_flash_boot_sram_contention_decode_fault_uart_gpio(dut):
    if gl:
        return

    # Program: contend instruction fetch against executable-SRAM writes/reads,
    # round-trip data SRAM, emit "TEST" on UART, then deliberately access an
    # unmapped address. The trap handler checks the sticky bus-fault status
    # and marks success with GPIO pattern 0x2aa (0x155 means status was absent).
    words = [
        0x000102B7,                  # lui   t0,0x10 (execute SRAM base)
        0x20028293,                  # addi  t0,t0,0x200
        0x5A500313,                  # addi  t1,x0,0x5a5
        _rv_sw(6, 5, 0),             # store into the fetched executable SRAM
        _rv_lw(7, 5, 0),             # load back while instruction fetch runs
        0x00020437,                  # lui   s0,0x20 (data SRAM base)
        _rv_sw(7, 8, 0),             # store to private data SRAM
        _rv_lw(9, 8, 0),             # read back from private data SRAM
        0x40000537,                  # lui   a0,0x40000 (GPIO)
        _rv_sw(7, 10, 0),            # show executable-SRAM readback
        _rv_sw(9, 10, 0),            # show data-SRAM readback
        _rv_sw(6, 10, 4),            # enable GPIO outputs
        0x400012B7,                  # lui   t0,0x40001 (UART base)
        0x54455337,                  # lui   t1,0x54455
        0x35430313,                  # addi  t1,t1,0x354 ("TEST")
        _rv_sw(6, 5, 8),             # enqueue one UART console word
        0x000102B7,                  # lui   t0,0x10 (trap handler in SRAM)
        0x10028293,                  # addi  t0,t0,0x100
        _rv_csrrw(0, 5, 0x305),      # csrrw x0,mtvec,t0
        0x40004337,                  # lui   t1,0x40004 (unmapped region)
        _rv_lw(7, 6, 0),             # expected load access fault
        0x0000006F,                  # jal   x0,0 if no fault occurred
    ]
    words.extend([0x00000013] * (64 - len(words)))
    words.extend([
        0x400002B7,                  # 0x100: lui   t0,0x40000 (GPIO/status)
        _rv_lw(6, 5, 16),            #       lw    t1,16(t0)
        0x01037313,                  #       andi  t1,t1,16 (sticky bus fault)
        _rv_beq(6, 0, 20),           #       beq   t1,x0,fail
        0x2AA00393,                  #       addi  t2,x0,0x2aa (success)
        _rv_sw(7, 5, 0),             #       sw    t2,0(t0)
        _rv_sw(7, 5, 4),             #       sw    t2,4(t0)
        0x0000006F,                  #       jal   x0,0
        0x15500393,                  # fail: addi  t2,x0,0x155
        _rv_sw(7, 5, 0),
        _rv_sw(7, 5, 4),
        0x0000006F,
    ])
    image = b"".join(word.to_bytes(4, "little") for word in words)
    image += bytes(1024 - len(image))
    transactions = []

    dut.clk.value = 0
    dut.rst_n.value = 0
    dut.input_in.value = 0b10
    dut.bidir_in.value = 1 << 4
    await start_clock(dut.clk, 10)

    async def drive_usb_clock():
        while True:
            dut.input_in.value = int(dut.input_in.value) ^ 1
            await Timer(USB_CLK_HALF_PERIOD_NS, "ns")

    cocotb.start_soon(drive_usb_clock())
    flash_task = cocotb.start_soon(_spi_nor_model(dut, image, transactions))
    uart_task = cocotb.start_soon(_capture_uart_bytes(dut.bidir_out, 0, 4))

    await Timer(250, "ns")
    dut.rst_n.value = 1

    expected_gpio = 0x5A5
    for _ in range(200_000):  # 20 ms bound at the 10 MHz system clock.
        await RisingEdge(dut.clk)
        direction = (int(dut.bidir_oe.value) >> 10) & ((1 << 30) - 1)
        output = (int(dut.bidir_out.value) >> 10) & ((1 << 30) - 1)
        if direction == expected_gpio and output == expected_gpio:
            break
    else:
        raise AssertionError(
            "executable/data SRAM readback did not reach GPIO; "
            f"flash transactions={transactions}, "
            f"sys_reset_n={int(dut.sys_reset_n_r.value)}, "
            f"pc=0x{int(dut.instr_address.value):08x}, "
            f"qspi_start={int(dut.qspi_start.value)}, "
            f"qspi_busy={int(dut.qspi_busy.value)}, "
            f"qspi_cs_n={int(dut.qspi_cs_n.value)}, "
            f"qspi_sclk={int(dut.qspi_sclk.value)}, "
            f"qspi_rx_valid={int(dut.qspi_rx_valid.value)}, "
            f"qspi_rx_pop={int(dut.qspi_rx_pop.value)}, "
            f"data_req={int(dut.data_req.value)}, "
            f"data_gnt={int(dut.data_gnt.value)}, "
            f"data_rvalid={int(dut.data_rvalid.value)}, "
            f"data_pending={int(dut.data_pending_r.value)}, "
            f"data_address=0x{int(dut.data_address.value):08x}"
        )

    expected_gpio = 0x2AA
    for _ in range(200_000):
        await RisingEdge(dut.clk)
        direction = (int(dut.bidir_oe.value) >> 10) & ((1 << 30) - 1)
        output = (int(dut.bidir_out.value) >> 10) & ((1 << 30) - 1)
        if direction == expected_gpio and output == expected_gpio:
            break
    else:
        raise AssertionError(
            "unmapped load did not set sticky fault and reach the success trap handler"
        )

    assert transactions == [(0x03, 0x00, 0x00, 0x00)]
    assert await with_timeout(uart_task, 100, "us") == b"TEST"
    flash_task.cancel()


def chip_top_runner():

    proj_path = Path(__file__).resolve().parent

    sources = []
    defines = {"FUNCTIONAL": True}
    includes = [proj_path / "../src/"]

    if gl:
        defines[f"PDK_{pdk.replace('-','_')}"] = True
        defines[f"SCL_{scl}"] = True
        defines[f"PAD_{pad}"] = True
        defines[f"SRAM_{sram}"] = True

        # We use the powered netlist
        sources.append(proj_path / f"../final/pnl/{hdl_toplevel}.pnl.v")

        defines["USE_POWER_PINS"] = True
    else:
        # Match the checked-in ASIC source closure: native peripheral IP,
        # system adapters, the relocated Ibex snapshot, then the SoC wrapper.
        sources.extend((
            proj_path / "../../hw/soc/src/soc_sync_fifo.sv",
            proj_path / "../../hw/soc/src/soc_sram_word_service.sv",
            proj_path / "../../hw/ip/UART/src/uart_telemetry.sv",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/phy_rx.v",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/phy_tx.v",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/sie.v",
            proj_path / "../../hw/ip/USB_FS_CDC/src/usb_fs_cdc_ctrl_endp.v",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/bulk_endp.v",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/in_fifo.v",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/out_fifo.v",
            proj_path / "../../hw/ip/USB_FS_CDC/vendor/ulixxe_usb_cdc/usb_cdc/usb_cdc.v",
            proj_path / "../../hw/ip/USB_FS_CDC/src/usb_fs_cdc_device.sv",
            proj_path / "../src/asic_boot_rom.sv",
            proj_path / "../src/asic_spi_nor_master.sv",
        ))
        # Consume the authoritative existing EmitTop output directly; do not
        # copy it into the ASIC tree or trigger regeneration from this runner.
        generated = Path(os.getenv(
            "IBEX_GENERATED_DIR",
            proj_path / "../../hw/ip/deadhorse_mcu/build/asic/asic",
        )).resolve()
        filelist = generated / "filelist.f"
        sources.extend(
            generated / name.strip()
            for name in filelist.read_text().splitlines()
            if name.strip()
        )
        sources.append(proj_path / "../src/chip_core.sv")
        sources.append(proj_path / "chip_core_sim_cells.sv")

    sources.append(proj_path / "../../hw/soc/test/soc_sram_1024x8_sim.sv")
    if gl:
        sources += [
            Path(pdk_root) / pdk / "libs.ref" / scl / "verilog" / f"{scl}.v",
            *(
                [Path(pdk_root) / pdk / "libs.ref" / scl / "verilog" / "primitives.v"]
                if scl != "gf180mcu_as_sc_mcu7t3v3" else []
            ),
            Path(pdk_root) / pdk / f"libs.ref/{pad}/verilog/{pad}.v",
            proj_path / "../ip/gf180mcu_ws_ip__logo/vh/gf180mcu_ws_ip__logo.v",
            proj_path / "../ip/gf180mcu_ws_ip__marker/vh/gf180mcu_ws_ip__marker.v",
            proj_path / "../ip/gf180mcu_ws_ip__qrcode_id/vh/gf180mcu_ws_ip__qrcode_id.v",
            proj_path / "../ip/gf180mcu_ws_ip__shuttle_id/vh/gf180mcu_ws_ip__shuttle_id.v",
            proj_path / "../ip/gf180mcu_ws_ip__project_id/vh/gf180mcu_ws_ip__project_id.v",
        ]

    build_args = []

    if sim == "icarus":
        # For debugging
        # build_args = ["-Winfloop", "-pfileline=1"]
        pass

    if sim == "verilator":
        build_args = ["--timing"]
        if gl:
            build_args.extend(["--trace", "--trace-fst", "--trace-structs"])
        if not gl:
            build_args.extend([
                "-GNUM_INPUT_PADS=12",
                "-GNUM_BIDIR_PADS=40",
                "-GNUM_ANALOG_PADS=2",
            ])

    runner = get_runner(sim)
    runner.build(
        sources=sources,
        hdl_toplevel=hdl_toplevel,
        defines=defines,
        always=True,
        includes=includes,
        build_args=build_args,
        build_dir=Path(os.getenv("SIM_BUILD", "sim_build")).resolve(),
        waves=gl,
    )

    plusargs = []

    runner.test(
        hdl_toplevel=hdl_toplevel,
        test_module="chip_top_tb",
        plusargs=plusargs,
        waves=gl,
    )


if __name__ == "__main__":
    chip_top_runner()
