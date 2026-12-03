# SoC Simulation Testbench Architecture

The project-owned Cocotb benches compile the source set in [`soc_top.f`](../src/soc_top.f) with Verilator. [`soc_sram_1024x8_sim.sv`](soc_sram_1024x8_sim.sv) is a functional **test-only** model of the 1024x8 macro; ASIC elaboration uses a PDK black box. The runner summaries and exact limits are in [verification.md](../docs/verification.md).

```mermaid
flowchart TD
  RTL["soc_top.f connected RTL"] --> MAKE["independent Makefile runner"]
  MODEL["test-only 1024 x 8 SRAM model"] --> SIM["Verilator and Cocotb"]
  MAKE --> SIM
  SIM --> MESH["mesh and SRAM tests"]
  SIM --> TOP["integrated booted core/top tests"]
  SIM --> EP["mailbox and stream endpoint test"]
  SIM --> HOST["host UART test"]
  SIM --> BR["four-phase bridge test"]
  SIM --> BOOT["SPI-NOR boot test"]
  SIM --> USB["integrated USB host test"]
  SIM --> XML["separate XML and build directories"]
```

| Runner | Main bench | Primary checks |
|---|---|---|
| `Makefile` | `tb_soc_mesh` / `tb_soc_sram` | XY route, two-flit backpressure, word SRAM sequencing, masks and range errors |
| `Makefile.top` | `tb_soc_top` | SPI image boot, real cores, mailbox, reset/retry and error cases |
| `Makefile.top` with [`test_soc_qspi_mesh`](test_soc_qspi_mesh.py) | `tb_soc_top` | Both real cores contend on QSPI; selected-slave partial-word reset, fresh boot/TX and host-UART RX MMIO identity/data/CRC |
| `Makefile.top` with [`test_soc_uart_mesh`](test_soc_uart_mesh.py) | `tb_soc_top` | Real-core UART contention; active TX/incomplete RX reset with an occupied queue and pending UART request; fresh wire data and QSPI/USB response isolation |
| `Makefile.endpoints` | endpoint bench | Mailbox protocol and stream FIFO status/order/drop/backpressure |
| `Makefile.host` | host UART bench | Frame CRC, request/response and packet backpressure |
| `Makefile.bridge` | four-phase bridge bench | Request/response sequence, held bundled data, reset/abort |
| `Makefile.boot` | boot-specific bench | Header rejection, stalled write, injected memory error |
| `Makefile.usb` | `tb_soc_usb_host` | Digital pad-level enumeration/control and bulk-MMIO path |
| [`Makefile.peripheral_mesh`](Makefile.peripheral_mesh) | [`tb_soc_peripheral_mesh`](tb_soc_peripheral_mesh.sv) | Two-source contention for the real Manchester endpoint; response identity, exact bit order, stalled response and reset recovery |

The maintained aggregate has **11 simulation cases across seven runners**. `make -C hw/soc sim-firmware SIM=verilator` is a separate **one-case** run using the checked compiled RV32E smoke image; it validates the image before starting simulation. These numbers must not be conflated. The compiled image is not production firmware.
The dedicated [`test_soc_firmware.py`](test_soc_firmware.py) module reuses the
existing firmware scoreboard without registering unrelated top tests; the XML
therefore contains one executed case, not two filtered-out skips.

The separate peripheral-mesh campaign runner adds two cases outside that aggregate.
It connects the actual 4x2 mesh, one-bit Manchester MMIO endpoint, and codec at
40 MHz with four clocks per bit. Test initiators stand in for the two cores;
this is not MCU instruction-execution or Ethernet electrical verification.
Run `make -C hw/soc/test -f Makefile.peripheral_mesh SIM=verilator` for direct
debugging, or use the [hash-backed campaign spec](../../../tools/verification/specs/SoC-manchester-mesh-spec.json)
with the [evidence recorder](../../../tools/verification/README.md) to update
current results and runtime coverage witnesses.

The separate [booted QSPI campaign spec](../../../tools/verification/specs/SoC-qspi-mesh-spec.json)
adds one case outside the aggregate. Both real cores write and repeatedly poll
the shared QSPI endpoint; flat wrapper probes establish simultaneous mesh
traffic. Reset aborts a selected partial word with queued work, then a fresh
image transmits two distinct words and the host drains RX through UART/MMIO.
Queued TX words use a continuous-CS burst: deselection aborts a prefetched
next word. This is digital pad and protocol evidence, not electrical sign-off.

The [UART SoC campaign spec](../../../tools/verification/specs/UART-UART-soc-mmio-top-spec.json)
runs the two maintained top cases plus a separate UART reset/isolation case.
The extra case boots both real cores, aborts serial activity with another
word queued and a real UART MMIO request pending, then boots distinct fresh
words. Independent 8N1 stimulus and decoding reject old, missing, duplicate or
extra TX and partial pre-reset RX. Host-UART transactions to QSPI, USB and UART
check endpoint/tag/address/CRC identity and the documented RX-empty bit.
It uses the maintained runner's default flags and an isolated parent build;
no thread override, fake core or private-state forcing is needed.

Parent campaign specs list their selected test modules, imported local
helpers, wrappers and SRAM model explicitly. Generated XML/coverage files
from other runners are not source dependencies; this prevents concurrent
evidence generation from falsely making an otherwise unchanged run stale.

## USB digital host model

[`tb_soc_usb_host.sv`](tb_soc_usb_host.sv) instantiates a lab-enabled `soc_top` and a second real `soc_top` at default-off settings. It resolves only digital logic-level D+/D- values between the host and lab DUT; it does not model analog line characteristics, electrical tolerances, compliance, or a physical cable. The host implementation is in [`test_soc_usb_host.py`](test_soc_usb_host.py).

```mermaid
flowchart LR
  HOST["Cocotb full-speed digital host"] <--> PADS["testbench pad resolver"]
  PADS <--> USB["lab-enabled USB D+/D- pads"]
  USB --> CDC["USB CDC device and app byte stream"]
  CDC <--> FIFO["USB stream MMIO endpoint FIFOs"]
  UART["host UART frame generator"] --> MESH["real host endpoint and packet mesh"]
  MESH <--> FIFO
  CTRL["parallel default-parameter SoC"] --> OFF["pull-up/OE/configured remain disabled"]
```

```mermaid
sequenceDiagram
  participant Host as "Cocotb host"
  participant Pads as "digital pad resolver"
  participant Dut as "lab-enabled USB device"
  participant App as "CDC app and USB MMIO FIFO"
  participant Debug as "host UART and mesh"
  Host->>Pads: "SE0 reset, J idle, SETUP and IN/OUT packets"
  Pads->>Dut: "digital D+/D- states and VBUS"
  Dut-->>Pads: "device packet or handshake on output-enabled pads"
  Pads-->>Host: "sampled pad states, decoded and CRC-checked"
  Host->>Dut: "control request; descriptor/address/configuration flow"
  Dut-->>Host: "DATA/ACK or expected unsupported-string STALL"
  Host->>Dut: "bulk OUT DATA0, duplicate DATA0, then DATA1"
  Dut->>App: "accepted nonduplicate bytes via app ready/valid"
  Debug->>App: "MMIO status and offset-4 RX reads over real mesh"
  Debug->>App: "offset-8 TX writes over real mesh"
  Host->>Dut: "bulk IN polls; empty queue NAKs, queued bytes return DATA0/DATA1"
```

The exercised control path requests device/configuration descriptors, assigns address 5, sets configuration 1, reads configuration state, and checks an unsupported string STALL. Bulk OUT data is checked for CRC and DATA PID toggling; duplicate DATA0 is ACKed but is not delivered twice. The test then reads the received bytes through host-UART/debug, mesh, and USB MMIO. In the reverse direction it pushes bytes through MMIO and verifies bulk IN payload/toggle behavior, empty-endpoint NAK, delayed-data retries and SOFs. VID/PID `ffff:0001` are unallocated lab placeholders; this test is possible only with `USB_LAB_DEVELOPMENT_ENABLE=1` and makes **no electrical/compliance claim**. The second default-parameter SoC remains unattached under the same VBUS and host activity.

## Running

From the workspace root, examples are `make -C hw/soc/test -f Makefile.usb sim SIM=verilator` and `make -C hw/soc sim-all SIM=verilator`. Individual runners use separate build directories and XML result files. See [verification](../docs/verification.md) for all recorded commands, results, tools, and caveats.
