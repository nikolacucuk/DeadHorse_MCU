# Build in the pinned native environment, from the native MCU root directory.
OUT ?= build/asic
CC := riscv64-unknown-elf-gcc
OBJCOPY := riscv64-unknown-elf-objcopy
PYTHON ?= python3
SRC := sw/boot/asic

.PHONY: all integer-fixture update-fixture pad-fixture
all: $(OUT)/lite_boot.bin $(OUT)/lite_boot.vmem $(OUT)/boot_rom.sv
integer-fixture: $(OUT)/integer-link/image.bin
update-fixture: $(OUT)/update-fixture/image.bin
pad-fixture: $(OUT)/pad-fixture/image.bin

$(OUT):
	mkdir -p $@

$(OUT)/lite_boot.elf: $(SRC)/lite_boot.S $(SRC)/lite_boot.ld | $(OUT)
	$(CC) -march=rv32i_zicsr -mabi=ilp32 -nostdlib -Wl,--no-relax -Wl,-T,$(SRC)/lite_boot.ld $< -o $@

$(OUT)/lite_boot.bin: $(OUT)/lite_boot.elf
	$(OBJCOPY) -O binary $< $@

$(OUT)/lite_boot.vmem: $(OUT)/lite_boot.elf
	$(OBJCOPY) -O verilog --verilog-data-width=4 --change-addresses=-0x30000000 $< $@

$(OUT)/boot_rom.elf: $(SRC)/rom_start.S $(SRC)/rom.c $(SRC)/image_reader.c $(SRC)/image_reader.h $(SRC)/rom.ld | $(OUT)
	$(CC) -march=rv32imc_zicsr_zifencei -mabi=ilp32 -Os -ffreestanding -fno-builtin -ffunction-sections -fdata-sections -nostdlib -Wl,--gc-sections -Wl,--no-relax -Wl,-T,$(SRC)/rom.ld $(SRC)/rom_start.S $(SRC)/rom.c $(SRC)/image_reader.c -o $@

$(OUT)/boot_rom.bin: $(OUT)/boot_rom.elf
	$(OBJCOPY) -O binary --only-section=.text $< $@

$(OUT)/boot_rom.sv: $(OUT)/boot_rom.bin $(SRC)/emit_rom.py
	$(PYTHON) $(SRC)/emit_rom.py $< $@

$(OUT)/integer-link/image.bin: dv/soc/integer_link_fixture.S sw/boot/application-rv32imc.ld sw/boot/image.py
	mkdir -p $(OUT)/integer-link
	$(CC) -march=rv32imc -mabi=ilp32 -nostdlib -Wl,--no-relax -Wl,-T,sw/boot/application-rv32imc.ld $< -o $(OUT)/integer-link/fixture.elf
	$(OBJCOPY) -O binary --only-section=.text $(OUT)/integer-link/fixture.elf $(OUT)/integer-link/imem.bin
	$(OBJCOPY) -O binary --only-section=.data $(OUT)/integer-link/fixture.elf $(OUT)/integer-link/dmem.bin
	$(PYTHON) sw/boot/image.py pack --imem $(OUT)/integer-link/imem.bin --dmem $(OUT)/integer-link/dmem.bin --entry 0x20000000 --imem-size 4 --dmem-size 20 --flash-capacity 0x40000 --output $@

$(OUT)/update-fixture/image.bin: dv/soc/update_fixture.S sw/boot/application-rv32imc.ld sw/boot/image.py
	mkdir -p $(OUT)/update-fixture
	$(CC) -march=rv32imc_zicsr_zifencei -mabi=ilp32 -nostdlib -Wl,--no-relax -Wl,-T,sw/boot/application-rv32imc.ld $< -o $(OUT)/update-fixture/application.elf
	$(OBJCOPY) -O binary --only-section=.text $(OUT)/update-fixture/application.elf $(OUT)/update-fixture/imem.bin
	$(OBJCOPY) -O binary --only-section=.data $(OUT)/update-fixture/application.elf $(OUT)/update-fixture/dmem.bin
	$(PYTHON) sw/boot/image.py pack --imem $(OUT)/update-fixture/imem.bin --dmem $(OUT)/update-fixture/dmem.bin --entry 0x20000000 --imem-size 16384 --dmem-size 16384 --flash-capacity 0x40000 --output $@

$(OUT)/pad-fixture/image.bin: dv/soc/pad_fixture.S sw/boot/application-rv32imc.ld sw/boot/image.py
	mkdir -p $(OUT)/pad-fixture
	$(CC) -march=rv32imc_zicsr_zifencei -mabi=ilp32 -nostdlib -Wl,--no-relax -Wl,-T,sw/boot/application-rv32imc.ld $< -o $(OUT)/pad-fixture/application.elf
	$(OBJCOPY) -O binary --only-section=.text $(OUT)/pad-fixture/application.elf $(OUT)/pad-fixture/imem.bin
	$(OBJCOPY) -O binary --only-section=.data $(OUT)/pad-fixture/application.elf $(OUT)/pad-fixture/dmem.bin
	$(PYTHON) sw/boot/image.py pack --imem $(OUT)/pad-fixture/imem.bin --dmem $(OUT)/pad-fixture/dmem.bin --entry 0x20000000 --imem-size 16384 --dmem-size 16384 --flash-capacity 0x40000 --output $@
