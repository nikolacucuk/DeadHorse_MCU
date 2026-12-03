//------------------------------------------------------------------------------------------------//
// rv_flit_if — shared 64-bit flit-facing ready/valid interface.
//------------------------------------------------------------------------------------------------//
// Consolidation note (neural_mesh verification wave, 2026-05-17):
//
//   This file is bit-identical to the rv_flit_if previously copied per-formal-task under
//   hw/ip/{host_gateway,neural_mesh}/formal/<task>/src/rv_flit_if.sv.  It is added to
//   hw/common/interfaces/ so per-IP testbench Makefiles (including the new neural_mesh
//   cocotb harness) can pick it up from a single shared location instead of copying.
//
//   This change introduces no behavioural difference — the interface body is unchanged
//   from the formal-task copies — it simply gives the file a canonical home.
//------------------------------------------------------------------------------------------------//

`include "mcu_flit_types.vh"

interface rv_flit_if;

    logic                  valid;
    logic                  ready;
    logic                  is_header;
    logic [1:0]            vc;
    logic [FLIT_WIDTH-1:0] flit;

    modport tx(
        output valid,
        output is_header,
        output vc,
        output flit,
        input  ready
    );

    modport rx(
        input  valid,
        input  is_header,
        input  vc,
        input  flit,
        output ready
    );

    modport monitor(
        input valid,
        input ready,
        input is_header,
        input vc,
        input flit
    );

endinterface
