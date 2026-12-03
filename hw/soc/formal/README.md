# SoC Leaf Formal Harnesses

[`soc_safety.sby`](soc_safety.sby) checks the real [`soc_sync_fifo.sv`](../src/soc_sync_fifo.sv), [`soc_four_phase_bridge.sv`](../src/soc_four_phase_bridge.sv), and [`soc_packet_link_endpoint.sv`](../src/soc_packet_link_endpoint.sv) RTL. It defines six tasks: BMC and cover for each of those three leaves. This is bounded leaf-level evidence, not an integrated `soc_top` proof. No electrical CDC, metastability, bundled-data physical timing, board behavior, or unbounded liveness is modeled or claimed.

```mermaid
flowchart TD
  RTL["hw/soc/src real RTL"] --> FIFO["soc_sync_fifo"]
  RTL --> BR["soc_four_phase_bridge"]
  RTL --> PKT["soc_packet_link_endpoint + config package"]
  HF["three harnesses and assumptions"] --> FIFO
  HF --> BR
  HF --> PKT
  FIFO --> FB["fifo_bmc / fifo_cover"]
  BR --> BB["bridge_bmc / bridge_cover"]
  PKT --> PB["packet_bmc / packet_cover"]
  FB --> OUT["six bounded jobs; no integrated proof"]
  BB --> OUT
  PB --> OUT
```

## Harness/assertion map

| Harness | DUT and modeled behavior | Main assertions/checks | Covers |
|---|---|---|---|
| [`soc_sync_fifo_formal.sv`](soc_sync_fifo_formal.sv) | Real FIFO at width 8, depth 3; unconstrained read/write/clear and a reference queue | Occupancy, full/empty, first read data, accepted read/write ordering and simultaneous operations | Full with read/write; empty write; pointer wrap; clear while nonempty; read pointer wrap |
| [`soc_four_phase_bridge_formal.sv`](soc_four_phase_bridge_formal.sv) | Real bridge; modeled single outstanding request/response | Request valid/payload held under ready stall; payload identity; request ack follows acceptance; response data/error stable while requested; reset outputs quiescent | Request accept; response accept; native response request/ack; reset abort after stalled request |
| [`soc_packet_link_formal.sv`](soc_packet_link_formal.sv) | Real packet-link endpoint and package | TX header/payload ordering and identity, VC selection, backpressure hold; RX reconstruction, matching VC, malformed counter, packet-ready stall | Packet acceptance; TX stall/header/payload beats; RX stall and acceptance (six covers) |

### Assumptions and proof scope

- **FIFO:** initial state is constrained to reset convergence; read, write, and clear are otherwise unconstrained, including simultaneous operations. Scoreboard checks are bounded.
- **Bridge:** request source holds request and bundle until accepted; the clocked response source offers at most one response for each accepted request and holds its payload while stalled; response follows an accepted request; native response acknowledge follows four-phase hold-until-request-low behavior. Inputs are quiescent during reset. Later reset assertion remains unconstrained.
- **Packet link:** packet TX and incoming flit sources retain valid and payload while stalled; reset may cancel work. The first sampled state is treated as reset convergence, and assertions/covers are checked after that sample.
- Covers prove reachability only. The harnesses do not prove fairness, unbounded progress, integrated core/boot/mesh behavior, or timing/metastability constraints.

| Job pair | BMC depth | Cover depth | Recorded result |
|---|---:|---:|---|
| FIFO | 24 | 24 | PASS; five representative covers reached by step 4 |
| Bridge | 32 | 40 | PASS; four representative covers reached by step 8 |
| Packet link | 32 | 40 | PASS; all six packet-link covers reached |

All **six bounded BMC/cover jobs passed** in the approved `wafer-space-gf180ns` lane using Yosys 0.69 with the pinned Slang plugin, SBY 0.69, and Bitwuzla 0.9.0. The maintained dispatcher also passed from the base ASIC shell. These results are not induction or whole-SoC proof.

## Reproducible wafer-space tool lane

Run in the retained `wafer-space-gf180ns` container with the workspace mounted at `/workspace`. Enter the base ASIC Nix shell; the focused shell uses the pinned Yosys, Slang plugin, and Bitwuzla package set:

```sh
cd /workspace
nix-shell --option warn-dirty false asic/shell.nix --run \
  'cd /workspace/hw/soc/formal && nix-shell --option warn-dirty false shell.nix --run "sby -f soc_safety.sby"'
```

The maintained target can be run in the nested environment:

```sh
cd /workspace
nix-shell --option warn-dirty false asic/shell.nix --run \
  'nix-shell --option warn-dirty false hw/soc/formal/shell.nix --run "make -C hw/soc formal"'
```

The formal shell is scoped to this directory and takes packages from the checked-in ASIC lock. Its Yosys wrapper loads Slang. It does not modify global packages or copy third-party source. See [verification](../docs/verification.md) for whole-project evidence counts and nonclaims.
