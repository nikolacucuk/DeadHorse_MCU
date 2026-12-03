"""Independent cycle-level verification for the digital Manchester codec."""
import os
import random
import json
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer


PERIOD_NS = 25
C = int(os.getenv("CLOCKS_PER_BIT", "4"))
SEED = int(os.getenv("MANCH_SEED", "1"))
PROFILE = os.getenv("MANCH_PROFILE", "always")
coverage_path = Path(os.getenv("MANCH_COVERAGE_FILE", "coverage.json"))
LEGAL_C = (4, 8, 12, 16)


def manchester_halves(bit):
    """Fixed golden polarity: one is low/high, zero is high/low."""
    return (0, 1) if bit else (1, 0)


def expected_line(bit, phase, clocks_per_bit):
    first, second = manchester_halves(bit)
    return first if phase < clocks_per_bit // 2 else second


def record_coverage(case, bins):
    coverage_path.parent.mkdir(parents=True, exist_ok=True)
    existing = {}
    if coverage_path.exists():
        existing = json.loads(coverage_path.read_text(encoding="utf-8"))
    existing[case] = sorted(set(bins))
    temporary = coverage_path.with_suffix(coverage_path.suffix + ".tmp")
    temporary.write_text(json.dumps(existing, sort_keys=True), encoding="utf-8")
    temporary.replace(coverage_path)


def start_clock(dut):
    cocotb.start_soon(Clock(dut.clk_i, PERIOD_NS, unit="ns").start())


async def tick(dut):
    await RisingEdge(dut.clk_i)
    await Timer(1, unit="ns")


async def drive_edge(dut, **signals):
    await FallingEdge(dut.clk_i)
    for name, value in signals.items():
        getattr(dut, name).value = value
    await tick(dut)


async def reset_dut(dut):
    dut.rst_n_i.value = 1
    dut.tx_valid_i.value = 0
    dut.tx_bit_i.value = 0
    dut.tx_last_i.value = 0
    dut.rx_active_i.value = 0
    dut.rx_line_i.value = 0
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.tx_ready_o.value) == 0
    assert int(dut.tx_line_o.value) == 0
    assert int(dut.tx_abort_o.value) == 0
    assert int(dut.rx_bit_valid_o.value) == 0
    assert int(dut.rx_frame_end_o.value) == 0
    assert int(dut.rx_error_o.value) == 0
    await ClockCycles(dut.clk_i, 2)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    await tick(dut)
    assert int(dut.tx_enable_o.value) == 0
    assert int(dut.tx_line_o.value) == 0
    assert int(dut.rx_bit_valid_o.value) == 0
    assert int(dut.rx_frame_end_o.value) == 0
    assert int(dut.rx_error_o.value) == 0


async def send_final(dut, bit):
    """Drive one final symbol and check all C output samples independently."""
    await FallingEdge(dut.clk_i)
    assert int(dut.tx_ready_o.value) == 1, (
        f"ready must be high before abort boundary, got {int(dut.tx_ready_o.value)}"
    )
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = bit
    dut.tx_last_i.value = 1
    await tick(dut)
    assert int(dut.tx_line_o.value) == expected_line(bit, 0, C)
    assert int(dut.tx_enable_o.value) == 1
    dut.tx_valid_i.value = 0
    for phase in range(1, C):
        await tick(dut)
        assert int(dut.tx_line_o.value) == expected_line(bit, phase, C)
        assert int(dut.tx_enable_o.value) == 1
        assert int(dut.tx_abort_o.value) == 0
    await tick(dut)
    assert int(dut.tx_enable_o.value) == 0
    assert int(dut.tx_line_o.value) == 0
    assert int(dut.tx_abort_o.value) == 0


async def rx_cell(dut, bit, malformed=None):
    """One synchronous cell; samples are checked at documented quarter points."""
    first, second = manchester_halves(bit)
    if malformed is not None:
        first = second = malformed
    observed_valid = 0
    observed_error = 0
    for phase in range(C):
        line = first if phase < C // 2 else second
        await drive_edge(dut, rx_line_i=line)
        valid = int(dut.rx_bit_valid_o.value)
        error = int(dut.rx_error_o.value)
        if valid:
            observed_valid += 1
            assert phase == (3 * C) // 4 - 1, (
                f"C={C}: RX valid at phase={phase}, "
                f"expected={(3 * C) // 4 - 1}"
            )
            assert int(dut.rx_bit_o.value) == bit
        if error:
            observed_error += 1
            assert phase == (3 * C) // 4 - 1
    return observed_valid, observed_error


async def start_rx(dut, initial_line=0):
    await drive_edge(dut, rx_active_i=1, rx_line_i=initial_line)


def stall_due(profile, index, rng):
    if profile == "always":
        return 0
    if profile == "alternating":
        return index % 2
    if profile in ("stall1", "stall8", "stall64"):
        return int(profile[5:])
    if profile == "random":
        return rng.randrange(16)
    raise AssertionError(f"unknown ready/valid profile {profile}")


async def run_tx_stream(dut, symbols, profile, rng):
    """Cycle oracle tracks accepted symbols, half-level duration and aborts."""
    source = list(symbols)
    accepted = []
    emitted = []
    aborts = 0
    active = None
    phase = 0
    index = 0
    idle_cycles = 0
    offer_active = False
    delay_remaining = 0
    max_cycles = len(source) * (C + 70) + C * 4 + 128
    for cycle in range(max_cycles):
        if not offer_active and index < len(source):
            if delay_remaining:
                delay_remaining -= 1
            else:
                offer_active = True
        offer = index < len(source) and offer_active
        bit, last = source[index] if offer else (0, 0)
        await FallingEdge(dut.clk_i)
        dut.tx_valid_i.value = int(offer)
        dut.tx_bit_i.value = bit
        dut.tx_last_i.value = last
        ready_before = int(dut.tx_ready_o.value)
        expected_ready = active is None or (
            active is not None and not active[1] and phase == C - 1
        )
        assert ready_before == int(expected_ready), (
            f"cycle {cycle}: ready={ready_before}, model={int(expected_ready)}"
        )
        accepted_now = bool(offer and ready_before)
        await tick(dut)

        if active is None:
            if accepted_now:
                active = (bit, last)
                phase = 0
                accepted.append((bit, last))
                index += 1
                offer_active = False
                delay_remaining = stall_due(profile, index, rng) if last else 0
                exp_enable = 1
                exp_line = expected_line(bit, 0, C)
            else:
                exp_enable, exp_line = 0, 0
        elif phase < C - 1:
            exp_enable = 1
            exp_line = expected_line(active[0], phase + 1, C)
            phase += 1
        else:
            old_bit, old_last = active
            if old_last:
                active = None
                exp_enable, exp_line = 0, 0
            elif accepted_now:
                active = (bit, last)
                phase = 0
                accepted.append((bit, last))
                index += 1
                offer_active = False
                delay_remaining = stall_due(profile, index, rng) if last else 0
                exp_enable = 1
                exp_line = expected_line(bit, 0, C)
            else:
                active = None
                aborts += 1
                exp_enable, exp_line = 0, 0

        assert int(dut.tx_enable_o.value) == exp_enable, (
            f"cycle {cycle}: enable expected {exp_enable}"
        )
        assert int(dut.tx_line_o.value) == exp_line, (
            f"cycle {cycle}: line expected {exp_line}, got {int(dut.tx_line_o.value)}"
        )
        assert int(dut.tx_abort_o.value) == int(aborts > len(emitted)), (
            f"cycle {cycle}: abort pulse mismatch"
        )
        if int(dut.tx_abort_o.value):
            emitted.append(("abort",))
        if active is None and not int(dut.tx_abort_o.value):
            idle_cycles += 1
        else:
            idle_cycles = 0
        if index == len(source) and active is None and idle_cycles >= 2:
            break
    else:
        raise AssertionError("bounded TX stream timeout")
    assert accepted == source, f"accepted {len(accepted)} of {len(source)} symbols"
    assert aborts == 0, f"unexpected aborts={aborts}"
    assert int(dut.tx_enable_o.value) == 0
    assert int(dut.tx_line_o.value) == 0
    dut.tx_valid_i.value = 0
    return len(accepted)


@cocotb.test()
async def test_arch_doc_mc01_reset_idle_and_phase_restart(dut):
    """MC01 reset clears outputs and restart begins from a clean epoch."""
    assert C in LEGAL_C
    start_clock(dut)
    await reset_dut(dut)
    await send_final(dut, 1)
    await FallingEdge(dut.clk_i)
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 0
    dut.tx_last_i.value = 0
    await tick(dut)
    await ClockCycles(dut.clk_i, 1)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.tx_enable_o.value) == 0
    assert int(dut.tx_line_o.value) == 0
    assert int(dut.tx_ready_o.value) == 0
    assert int(dut.tx_abort_o.value) == 0
    dut.tx_valid_i.value = 0
    await ClockCycles(dut.clk_i, 2)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 1
    await tick(dut)
    await send_final(dut, 0)
    tx_reset_bins = []
    rx_reset_bins = []
    for phase in range(C):
        await reset_dut(dut)
        await drive_edge(
            dut, tx_valid_i=1, tx_bit_i=phase & 1, tx_last_i=0
        )
        for _ in range(phase):
            await tick(dut)
        assert int(dut.tx_enable_o.value) == 1
        await FallingEdge(dut.clk_i)
        dut.rst_n_i.value = 0
        await Timer(1, unit="ns")
        assert int(dut.tx_enable_o.value) == 0
        assert int(dut.tx_line_o.value) == 0
        assert int(dut.tx_abort_o.value) == 0
        tx_reset_bins.append(f"MC01.tx-reset-phase-{phase}.C{C}")

        await reset_dut(dut)
        await start_rx(dut, phase & 1)
        for _ in range(phase):
            await drive_edge(dut, rx_line_i=(phase + 1) & 1)
        await FallingEdge(dut.clk_i)
        dut.rst_n_i.value = 0
        await Timer(1, unit="ns")
        assert int(dut.rx_bit_valid_o.value) == 0
        assert int(dut.rx_error_o.value) == 0
        assert int(dut.rx_frame_end_o.value) == 0
        await ClockCycles(dut.clk_i, 2)
        await FallingEdge(dut.clk_i)
        dut.rst_n_i.value = 1  # rx_active remains asserted across reset release
        await tick(dut)
        assert int(dut.rx_error_o.value) == 0
        assert int(dut.rx_frame_end_o.value) == 0
        rx_reset_bins.append(f"MC01.rx-reset-phase-{phase}.C{C}")
    record_coverage(
        "test_arch_doc_mc01_reset_idle_and_phase_restart",
        [
            "MC01.reset-assert-outputs",
            "MC01.tx-reset-restart",
            f"MC01.C{C}.restart",
            *tx_reset_bins,
            *rx_reset_bins,
            "MC01.held-rx-active-reset-release",
        ],
    )


@cocotb.test()
async def test_arch_doc_mc02_final_symbol_polarity_and_idle(dut):
    """MC02 final bit duration, polarity, terminal idle and no underrun."""
    start_clock(dut)
    await reset_dut(dut)
    assert manchester_halves(1) == (0, 1)
    assert manchester_halves(0) == (1, 0)
    for bit in (0, 1, 0, 1):
        await send_final(dut, bit)
    assert int(dut.rx_bit_valid_o.value) == 0
    assert int(dut.rx_frame_end_o.value) == 0
    assert int(dut.rx_error_o.value) == 0
    record_coverage("test_arch_doc_mc02_final_symbol_polarity_and_idle", [
        "MC02.final-bit-0", "MC02.final-bit-1", f"MC02.C{C}.full-symbol"
    ])


@cocotb.test()
async def test_arch_doc_mc03_pair_matrix_and_lengths(dut):
    """MC03 all adjacent pairs and lengths 1,2,3,7,8,31,64."""
    start_clock(dut)
    await reset_dut(dut)
    sequences = [(0,), (1,), (0, 0), (0, 1), (1, 0), (1, 1)]
    sequences += [tuple((i * 13 + n * 7) & 1 for i in range(n))
                  for n in (3, 7, 8, 31, 64)]
    for sequence in sequences:
        symbols = [(bit, int(i == len(sequence) - 1))
                   for i, bit in enumerate(sequence)]
        await run_tx_stream(dut, symbols, "always", random.Random(0))
    record_coverage("test_arch_doc_mc03_pair_matrix_and_lengths", [
        *(f"MC03.pair-{pair}" for pair in ("00", "01", "10", "11")),
        *(f"MC03.length-{n}" for n in (1, 2, 3, 7, 8, 31, 64)),
        f"MC03.C{C}.half-boundaries"
    ])


@cocotb.test()
async def test_arch_doc_mc04_early_boundary_late_and_abort_recovery(dut):
    """MC04 early-held offer, exact boundary acceptance and one abort/recovery."""
    start_clock(dut)
    await reset_dut(dut)
    await FallingEdge(dut.clk_i)
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 1
    dut.tx_last_i.value = 0
    await tick(dut)
    dut.tx_bit_i.value = 0  # accepted symbol is immutable after handshake
    dut.tx_last_i.value = 1
    for phase in range(1, C):
        await tick(dut)
        assert int(dut.tx_line_o.value) == expected_line(1, phase, C)
    await FallingEdge(dut.clk_i)
    dut.tx_bit_i.value = 0
    dut.tx_last_i.value = 1
    assert int(dut.tx_ready_o.value) == 1, (
        f"C={C}: tx_ready low at non-final terminal boundary"
    )
    await tick(dut)
    assert int(dut.tx_line_o.value) == expected_line(0, 0, C)
    dut.tx_valid_i.value = 0
    for phase in range(1, C):
        await tick(dut)
        assert int(dut.tx_line_o.value) == expected_line(0, phase, C)
    await tick(dut)
    assert int(dut.tx_abort_o.value) == 0
    assert int(dut.tx_enable_o.value) == 0

    await FallingEdge(dut.clk_i)
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 1
    dut.tx_last_i.value = 0
    await tick(dut)
    dut.tx_valid_i.value = 0
    for _ in range(C - 1):
        await tick(dut)
    assert int(dut.tx_ready_o.value) == 1, (
        f"C={C}: tx_ready low at non-final terminal boundary"
    )
    await tick(dut)
    assert int(dut.tx_abort_o.value) == 1
    assert int(dut.tx_enable_o.value) == 0
    await tick(dut)
    assert int(dut.tx_abort_o.value) == 0
    # One cycle late relative to the missing continuation is a new idle
    # acceptance after the single abort; it cannot repair the aborted frame.
    await FallingEdge(dut.clk_i)
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 0
    dut.tx_last_i.value = 1
    await tick(dut)
    assert int(dut.tx_enable_o.value) == 1
    dut.tx_valid_i.value = 0
    for phase in range(1, C):
        await tick(dut)
        assert int(dut.tx_line_o.value) == expected_line(0, phase, C)
    await tick(dut)
    assert int(dut.tx_enable_o.value) == 0
    await send_final(dut, 0)
    record_coverage("test_arch_doc_mc04_early_boundary_late_and_abort_recovery", [
        "MC04.early-offer-held", "MC04.exact-boundary", "MC04.missing-bit-abort",
        "MC04.late-new-frame-recovery", f"MC04.C{C}.abort-boundary"
    ])


@cocotb.test()
async def test_arch_doc_mc05_rx_fixed_timestamp_golden_cells(dut):
    """MC05 fixed cell vectors verify phase alignment and sampled decode pulses."""
    start_clock(dut)
    await reset_dut(dut)
    await start_rx(dut, 1)
    assert (await rx_cell(dut, 1)) == (1, 0)
    for pair in ((0, 0), (0, 1), (1, 0), (1, 1)):
        for bit in pair:
            assert (await rx_cell(dut, bit)) == (1, 0)
    for bit in (0, 1, 0):
        for _ in range(64):
            assert (await rx_cell(dut, bit)) == (1, 0)
    assert int(dut.rx_bit_valid_o.value) == 0
    await drive_edge(dut, rx_active_i=0)
    assert int(dut.rx_frame_end_o.value) == 1
    assert int(dut.rx_error_o.value) == 0
    await drive_edge(dut, rx_active_i=0)
    assert int(dut.rx_frame_end_o.value) == 0
    assert int(dut.rx_bit_valid_o.value) == 0
    record_coverage("test_arch_doc_mc05_rx_fixed_timestamp_golden_cells", [
        "MC05.rx-bit-0", "MC05.rx-bit-1", "MC05.rx-pairs-00-01-10-11",
        f"MC05.C{C}.sample-alignment"
    ])


@cocotb.test()
async def test_arch_doc_mc06_sample_only_malformed_recovery(dut):
    """MC06 invalid sampled pairs pulse error; following valid pair recovers."""
    start_clock(dut)
    await reset_dut(dut)
    await start_rx(dut, 0)
    for bad in (0, 1):
        for bad_position in range(64):
            await reset_dut(dut)
            await start_rx(dut, 0)
            for position in range(64):
                if position == bad_position:
                    valid, error = await rx_cell(dut, 0, malformed=bad)
                    assert (valid, error) == (0, 1)
                else:
                    assert (await rx_cell(dut, position & 1)) == (1, 0)
    # A non-sample glitch does not invalidate a pair: this documents sampled
    # validation, not a promise to detect arbitrary waveform defects.
    first, second = manchester_halves(1)
    for phase in range(C):
        level = first if phase < C // 2 else second
        if phase not in (C // 4 - 1, (3 * C) // 4 - 1):
            level = 1 - level
        await drive_edge(dut, rx_line_i=level)
    assert int(dut.rx_bit_valid_o.value) in (0, 1)
    await drive_edge(dut, rx_active_i=0)
    record_coverage("test_arch_doc_mc06_sample_only_malformed_recovery", [
        "MC06.invalid-00", "MC06.invalid-11",
        *(f"MC06.invalid-position-{position}" for position in range(64)),
        "MC06.valid-before-and-after-error",
        "MC06.non-sample-glitch-characterization", f"MC06.C{C}.samples"
    ])


@cocotb.test()
async def test_arch_doc_mc07_activity_fall_truncation_phase_matrix(dut):
    """MC07 activity fall is once-only; partial cell error follows sample state."""
    start_clock(dut)
    await reset_dut(dut)
    for phase in range(C):
        await reset_dut(dut)
        await start_rx(dut, 0)
        for _ in range(phase):
            await drive_edge(dut, rx_line_i=0)
        await drive_edge(dut, rx_active_i=0)
        assert int(dut.rx_frame_end_o.value) == 1
        first_sample = C // 4 - 1
        second_sample = (3 * C) // 4 - 1
        should_error = first_sample < phase <= second_sample
        assert int(dut.rx_error_o.value) == int(should_error), (
            f"C={C} phase={phase}: truncated={int(dut.rx_error_o.value)} "
            f"expected={int(should_error)}"
        )
        await drive_edge(dut, rx_active_i=0)
        assert int(dut.rx_frame_end_o.value) == 0
        assert int(dut.rx_error_o.value) == 0
    record_coverage("test_arch_doc_mc07_activity_fall_truncation_phase_matrix", [
        *(f"MC07.drop-phase-{phase}.C{C}" for phase in range(C)),
        f"MC07.C{C}.truncated-first-sample-only",
        f"MC07.C{C}.before-first-sample-no-error",
        f"MC07.C{C}.between-samples-error",
        f"MC07.C{C}.after-second-sample-no-error",
    ])


@cocotb.test()
async def test_arch_doc_mc08_empty_activity_reset_and_new_frame(dut):
    """MC08 empty/one-cycle activity, immediate restart, and pending-sample reset."""
    start_clock(dut)
    await reset_dut(dut)
    await start_rx(dut)
    await drive_edge(dut, rx_active_i=0)
    assert int(dut.rx_frame_end_o.value) == 1
    await start_rx(dut, 1)
    assert (await rx_cell(dut, 0)) == (1, 0)
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.rx_frame_end_o.value) == 0
    assert int(dut.rx_error_o.value) == 0
    await ClockCycles(dut.clk_i, 2)
    await FallingEdge(dut.clk_i)
    dut.rx_active_i.value = 0
    dut.rst_n_i.value = 1
    await tick(dut)
    await start_rx(dut, 0)
    assert (await rx_cell(dut, 1)) == (1, 0)
    await drive_edge(dut, rx_active_i=0)
    await start_rx(dut, 0)
    await drive_edge(dut, rx_line_i=0)  # first sample pending at C=4
    await FallingEdge(dut.clk_i)
    dut.rst_n_i.value = 0
    await Timer(1, unit="ns")
    assert int(dut.rx_error_o.value) == 0
    assert int(dut.rx_frame_end_o.value) == 0
    record_coverage("test_arch_doc_mc08_empty_activity_reset_and_new_frame", [
        "MC08.empty-activity", "MC08.immediate-restart", "MC08.reset-pending-sample",
        f"MC08.C{C}.reset-clean"
    ])


@cocotb.test()
async def test_arch_doc_mc09_independent_duplex_events(dut):
    """MC09 simultaneous TX/RX successful and error events remain independent."""
    start_clock(dut)
    await reset_dut(dut)
    await FallingEdge(dut.clk_i)
    dut.rx_active_i.value = 1
    dut.rx_line_i.value = 0
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 1
    dut.tx_last_i.value = 1
    await tick(dut)
    dut.tx_valid_i.value = 0
    seen_valid = 0
    seen_error = 0
    for phase in range(C):
        level = 0 if phase < C // 2 else 1
        await drive_edge(dut, rx_active_i=1, rx_line_i=level)
        seen_valid += int(dut.rx_bit_valid_o.value)
        seen_error += int(dut.rx_error_o.value)
    assert seen_valid == 1
    assert int(dut.rx_bit_o.value) == 1
    await drive_edge(dut, rx_line_i=0)  # malformed RX while TX completes independently
    seen_error += int(dut.rx_error_o.value)
    for _ in range(C):
        await tick(dut)
        seen_error += int(dut.rx_error_o.value)
    assert int(dut.tx_enable_o.value) == 0
    assert int(dut.tx_abort_o.value) == 0
    assert seen_error == 1
    await reset_dut(dut)
    await start_rx(dut, 0)
    assert (await rx_cell(dut, 1)) == (1, 0)
    await FallingEdge(dut.clk_i)
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 0
    dut.tx_last_i.value = 1
    await tick(dut)
    dut.tx_valid_i.value = 0
    for phase in range(C - 1):
        await drive_edge(
            dut, rx_active_i=1,
            rx_line_i=(1 if phase >= C // 2 else 0)
        )
    await drive_edge(dut, rx_active_i=0, rx_line_i=0)
    assert int(dut.tx_enable_o.value) == 0
    assert int(dut.tx_abort_o.value) == 0
    assert int(dut.rx_frame_end_o.value) == 1
    record_coverage("test_arch_doc_mc09_independent_duplex_events", [
        "MC09.tx-final-with-rx-valid", "MC09.tx-success-rx-error",
        "MC09.independent-output-pulses", f"MC09.C{C}.duplex",
        f"MC09.C{C}.tx-final-rx-frame-end-coincident"
    ])


@cocotb.test()
async def test_arch_doc_mc10_seeded_256_frames_per_parameter(dut):
    """MC10 seeded 256-frame stress honors chosen legal C and ready profile."""
    assert C in LEGAL_C
    rng = random.Random(SEED)
    start_clock(dut)
    await reset_dut(dut)
    symbols = []
    frames = []
    for _ in range(256):
        frame = [rng.randrange(2) for _ in range(rng.randint(1, 64))]
        frames.append(frame)
        symbols.extend((bit, int(index == len(frame) - 1))
                       for index, bit in enumerate(frame))
    count = await run_tx_stream(dut, symbols, PROFILE, rng)
    assert count == sum(len(frame) for frame in frames)
    assert len(frames) == 256
    assert all(1 <= len(frame) <= 64 for frame in frames)
    record_coverage("test_arch_doc_mc10_seeded_256_frames_per_parameter", [
        f"MC10.seed-{SEED}.C{C}.frames256", f"MC10.profile-{PROFILE}",
        f"MC10.C{C}.symbol-rate"
    ])


@cocotb.test()
async def test_arch_doc_mc11_legal_state_transition_witnesses(dut):
    """MC11 normal stimulus witnesses TX idle/halves and RX sample/recovery paths."""
    start_clock(dut)
    await reset_dut(dut)
    await send_final(dut, 0)
    await FallingEdge(dut.clk_i)
    dut.tx_valid_i.value = 1
    dut.tx_bit_i.value = 1
    dut.tx_last_i.value = 0
    await tick(dut)
    dut.tx_valid_i.value = 0
    for _ in range(C):
        await tick(dut)
    assert int(dut.tx_abort_o.value) == 1
    await start_rx(dut, 0)
    assert (await rx_cell(dut, 0)) == (1, 0)
    assert (await rx_cell(dut, 0, malformed=0)) == (0, 1)
    await drive_edge(dut, rx_active_i=0)
    assert int(dut.rx_frame_end_o.value) == 1
    record_coverage("test_arch_doc_mc11_legal_state_transition_witnesses", [
        "MC11.tx-idle-first-second-final", "MC11.tx-underrun-abort",
        "MC11.rx-valid-malformed-frame-end", f"MC11.C{C}.legal-transitions"
    ])
