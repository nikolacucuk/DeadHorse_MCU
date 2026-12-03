"""Register only the compiled-firmware case, without filtered-out XML skips."""
import cocotb

import test_soc_top


@cocotb.test()
async def boots_supplied_rv32e_image_and_checks_mailbox_and_dmem_markers(dut):
    await test_soc_top.run_supplied_firmware_checks(dut)
