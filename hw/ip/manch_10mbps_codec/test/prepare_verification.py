"""Generate the frozen codec atomic-bin registry and recorder run specs."""
from __future__ import annotations

from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
VERIFY = ROOT / "tools/verification/specs"
IP = "manch_10mbps_codec"
PLAN = "docs/verification/manch_10mbps_codec-cocotb-plan.md"
POLICY = "docs/verification-policy.md"
REGISTRY_REL = f"tools/verification/specs/{IP}-requirements.json"
CODEC = "hw/ip/manch_10mbps_codec"
SOC = "hw/soc/src"
RATIOS = (4, 8, 12, 16)
SEEDS = (1, 7, 12345)
PROFILES = ("always", "alternating", "stall1", "stall8", "stall64", "random")
MAIN_CASES = (
    "test_arch_doc_mc01_reset_idle_and_phase_restart",
    "test_arch_doc_mc02_final_symbol_polarity_and_idle",
    "test_arch_doc_mc03_pair_matrix_and_lengths",
    "test_arch_doc_mc04_early_boundary_late_and_abort_recovery",
    "test_arch_doc_mc05_rx_fixed_timestamp_golden_cells",
    "test_arch_doc_mc06_sample_only_malformed_recovery",
    "test_arch_doc_mc07_activity_fall_truncation_phase_matrix",
    "test_arch_doc_mc08_empty_activity_reset_and_new_frame",
    "test_arch_doc_mc09_independent_duplex_events",
    "test_arch_doc_mc10_seeded_256_frames_per_parameter",
    "test_arch_doc_mc11_legal_state_transition_witnesses",
)
MMIO_CASES = (
    "test_behavior_ms01_mmio_bit_push_loopback_and_rx_pop",
    "test_behavior_ms02_endpoint6_final_frames_and_idle_recovery",
    "test_behavior_ms04_invalid_mmio_requests_have_no_fifo_side_effect",
    "test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation",
    "test_behavior_ms03_rx_fifo_natural_full_drop_and_ordered_drain",
    "test_behavior_ms03_fifo_errors_and_saturating_drop_counter",
    "test_behavior_ms03_simultaneous_rx_arrival_and_mmio_pop",
    "test_behavior_ms03_backpressured_response_flit_stability_and_order",
)
INVALID_CASE = "test_arch_doc_mc10_invalid_parameter_builds_fail"
MAIN_LABELS = [
    f"verilator-c{c}-s{s}-{p}" for c in RATIOS for s in SEEDS for p in PROFILES
]
ICARUS_LABEL = "icarus-c4-s1-always"
NEGATIVE_LABEL = "verilator-negative-config"
MMIO_LABEL = "verilator-mmio"
ALL_NATIVE_LABELS = MAIN_LABELS + [ICARUS_LABEL]
CONTRACT_DIGEST = hashlib.sha256((ROOT / PLAN).read_bytes()).hexdigest()

bins: list[dict] = []


def profile_labels(c: int | None = None, seed: int | None = None,
                   profile: str | None = None) -> list[str]:
    labels = []
    for ratio in RATIOS:
        if c is not None and ratio != c:
            continue
        for value in SEEDS:
            if seed is not None and value != seed:
                continue
            for name in PROFILES:
                if profile is not None and name != profile:
                    continue
                labels.append(f"verilator-c{ratio}-s{value}-{name}")
    if c == 4 and seed in (None, 1) and profile in (None, "always"):
        labels.append(ICARUS_LABEL)
    return labels


def source_for(requirement: str) -> list[str]:
    if requirement.startswith("MS"):
        return [
            f"{SOC}/soc_top.sv:501-541",
            f"{SOC}/soc_stream_mmio_endpoint.sv:113-182",
            f"{SOC}/soc_packet_link_endpoint.sv:49-123",
        ]
    if requirement in ("MC01", "MC02", "MC03", "MC04", "MC11"):
        ranges = {
            "MC01": "57-118",
            "MC02": "49-118",
            "MC03": "49-118",
            "MC04": "49-118",
            "MC11": "34-118",
        }
    elif requirement == "MC10":
        ranges = {"MC10": "3-29,173-179"}
    else:
        ranges = {"MC05": "120-171", "MC06": "120-171",
                  "MC07": "120-171", "MC08": "120-171",
                  "MC09": "57-171"}
    return [
        f"{CODEC}/src/manch_10mbps_codec.sv:{ranges[requirement]}",
        f"{PLAN}:35-105",
    ]


def add(
    bin_id: str,
    requirement: str,
    test: str | None,
    profiles: list[str],
    stimulus: str,
    assertion: str,
    *,
    source: list[str] | None = None,
    level: str = "leaf",
    status: str = "NOT_RUN",
    runtime_required: bool = True,
    blocker: str = "",
) -> None:
    tests = [test] if test else []
    bins.append({
        "id": bin_id,
        "requirement_id": requirement,
        "bin_id": bin_id,
        "source_paths_and_lines": source or source_for(requirement),
        "approved_contract": f"{requirement}: {stimulus}",
        "module": "manch_10mbps_codec" if requirement.startswith("MC") else
                  "soc_stream_mmio_endpoint + manch_10mbps_codec",
        "level": level,
        "supported_configuration": {
            "CLOCKS_PER_BIT": list(RATIOS) if requirement.startswith("MC") else 4,
            "DATA_W": 1 if requirement.startswith("MS") else None,
            "endpoint_id": 6 if requirement.startswith("MS") else None,
        },
        "stimulus": stimulus,
        "independent_oracle": (
            "Python half-cell model and cycle-level ready/valid scoreboard"
            if requirement.startswith("MC") else
            "Packet field encoder/decoder and independent stream-bit expectation"
        ),
        "observable_assertion": assertion,
        "test_id": tests,
        "tests": tests,
        "required_profiles": profiles,
        "profiles": profiles,
        "reachability": "reachable" if status != "BLOCKED" else "unimplemented-or-unavailable",
        "owner": "manch_10mbps_codec execution; parent owns shared SoC integration",
        "approval_identity": "user authorization in session prompt dated 2026-11-14",
        "contract_digest": CONTRACT_DIGEST,
        "status": status,
        "runtime_required": runtime_required,
        **({"blocker": blocker} if blocker else {}),
    })


all_native = ALL_NATIVE_LABELS

# MC01: reset outputs, asynchronous assertion, every symbol/phase restart.
t = MAIN_CASES[0]
for bid, stimulus in (
    ("reset-assert-outputs", "assert asynchronous reset from idle and active state"),
    ("tx-reset-restart", "reset TX active and restart with a clean symbol"),
    ("held-rx-active-reset-release", "hold RX active across reset release"),
):
    add(f"MC01.{bid}", "MC01", t, all_native, stimulus,
        "all reset-controlled outputs clear immediately and restart has no ghost pulse")
for c in RATIOS:
    for phase in range(c):
        add(f"MC01.tx-reset-phase-{phase}.C{c}", "MC01", t, profile_labels(c),
            f"asynchronously reset TX at active cell phase {phase} of C={c}",
            "enable and line clear without abort")
        add(f"MC01.rx-reset-phase-{phase}.C{c}", "MC01", t, profile_labels(c),
            f"asynchronously reset RX at active cell phase {phase} of C={c}",
            "valid/end/error clear and held-active restart is clean")
    add(f"MC01.C{c}.restart", "MC01", t, profile_labels(c),
        f"clean reset/restart at CLOCKS_PER_BIT={c}",
        "first symbol starts from idle with reset outputs")

# MC02: final single-bit cells and polarity/duration.
t = MAIN_CASES[1]
for bit in (0, 1):
    add(f"MC02.final-bit-{bit}", "MC02", t, all_native,
        f"final TX symbol value {bit}",
        "line polarity and exactly C clocks are asserted; no abort")
for c in RATIOS:
    add(f"MC02.C{c}.full-symbol", "MC02", t, profile_labels(c),
        f"final symbol timing at CLOCKS_PER_BIT={c}",
        "C/2 samples per polarity half and idle line after final")

# MC03: adjacent values and representative frame lengths/continuous operation.
t = MAIN_CASES[2]
for pair in ("00", "01", "10", "11"):
    add(f"MC03.pair-{pair}", "MC03", t, all_native,
        f"continuous adjacent TX bits {pair}",
        "golden cell polarity, no inter-symbol gap, and one accept per bit")
for length in (1, 2, 3, 7, 8, 31, 64):
    add(f"MC03.length-{length}", "MC03", t, all_native,
        f"continuous frame of length {length}",
        "accepted/emitted symbol accounting and exact terminal behavior")
for c in RATIOS:
    add(f"MC03.C{c}.half-boundaries", "MC03", t, profile_labels(c),
        f"first and second half boundary at C={c}",
        "ready low except idle and permitted final non-final transfer edge")

# MC04: stable offers, boundary/missed transfer, abort and recovery.
t = MAIN_CASES[3]
for suffix, stimulus, assertion in (
    ("early-offer-held", "offer payload before ready and hold it stable",
     "no early consumption; exactly one boundary acceptance"),
    ("exact-boundary", "offer next symbol on legal terminal ready cycle",
     "next symbol starts on boundary with no idle gap"),
    ("missing-bit-abort", "withhold continuation until after non-final boundary",
     "one abort pulse and completed preceding symbol retained"),
    ("late-new-frame-recovery", "offer one cycle after abort",
     "aborted frame is not repaired; fresh idle acceptance succeeds"),
):
    add(f"MC04.{suffix}", "MC04", t, all_native, stimulus, assertion)
for c in RATIOS:
    add(f"MC04.C{c}.abort-boundary", "MC04", t, profile_labels(c),
        f"underrun at C={c} boundary",
        "abort is one cycle, final symbols never underrun")

# MC05: independently timestamped synchronous receive vectors.
t = MAIN_CASES[4]
for bit in (0, 1):
    add(f"MC05.rx-bit-{bit}", "MC05", t, all_native,
        f"RX decodes valid bit {bit}", "decoded value and one-cycle valid at second sample")
add("MC05.rx-pairs-00-01-10-11", "MC05", t, all_native,
    "all valid adjacent received bit pairs", "pair values decode in order")
for c in RATIOS:
    add(f"MC05.C{c}.sample-alignment", "MC05", t, profile_labels(c),
        f"fixed RX timestamps at C={c}",
        "sample pulse is at the documented quarter/three-quarter locations")

# MC06: every position of the 64-cell frame and sampled-only glitch behavior.
t = MAIN_CASES[5]
for malformed in ("00", "11"):
    add(f"MC06.invalid-{malformed}", "MC06", t, all_native,
        f"malformed received pair {malformed} at each frame position 0..63",
        "one error pulse, no valid bit, and later valid cells recover")
for position in range(64):
    add(f"MC06.invalid-position-{position}", "MC06", t, all_native,
        f"invalid sampled pair at frame position {position}",
        "error pulse at that position with valid neighbors decoding")
for suffix, stimulus in (
    ("valid-before-and-after-error", "valid cells surround malformed cell"),
    ("non-sample-glitch-characterization", "toggle line outside sample points"),
):
    add(f"MC06.{suffix}", "MC06", t, all_native, stimulus,
        "sample-only validation is observed; no complete waveform monitoring claim")
for c in RATIOS:
    add(f"MC06.C{c}.samples", "MC06", t, profile_labels(c),
        f"malformed and valid sample timing at C={c}",
        "only equal-valued sample pair is malformed")

# MC07: every activity drop phase; exact partial-cell error window.
t = MAIN_CASES[6]
for c in RATIOS:
    for phase in range(c):
        add(f"MC07.drop-phase-{phase}.C{c}", "MC07", t, profile_labels(c),
            f"drop activity at phase {phase} of C={c}",
            "one frame end; error only while first sample is pending")
    for suffix in ("truncated-first-sample-only", "before-first-sample-no-error",
                   "between-samples-error", "after-second-sample-no-error"):
        add(f"MC07.C{c}.{suffix}", "MC07", t, profile_labels(c),
            f"partial RX cell boundary at C={c}",
            "observed error matches precise first-sample-pending RTL behavior")

# MC08: empty, one-cycle and immediate restart, pending-sample reset.
t = MAIN_CASES[7]
for suffix, stimulus in (
    ("empty-activity", "empty/one-cycle activity"),
    ("immediate-restart", "new activity immediately after frame end"),
    ("reset-pending-sample", "reset while first sample is pending"),
):
    add(f"MC08.{suffix}", "MC08", t, all_native, stimulus,
        "no stale sample, output pulse, or end event leaks into next epoch")
for c in RATIOS:
    add(f"MC08.C{c}.reset-clean", "MC08", t, profile_labels(c),
        f"activity transitions and reset at C={c}",
        "new frame starts with cleared phase/sample state")

# MC09: concurrent independent channels and coincident frame-end event.
t = MAIN_CASES[8]
for suffix, stimulus in (
    ("tx-final-with-rx-valid", "successful final TX concurrent with valid RX"),
    ("tx-success-rx-error", "TX success concurrent with malformed RX"),
    ("independent-output-pulses", "overlapping channel output pulses"),
):
    add(f"MC09.{suffix}", "MC09", t, all_native, stimulus,
        "each channel's valid/error/abort/end pulse is checked independently")
for c in RATIOS:
    add(f"MC09.C{c}.duplex", "MC09", t, profile_labels(c),
        f"concurrent TX/RX at C={c}",
        "TX and RX event counts remain independent")
    add(f"MC09.C{c}.tx-final-rx-frame-end-coincident", "MC09", t,
        profile_labels(c), f"TX final completion coincident with RX activity fall at C={c}",
        "TX idle/no abort and RX frame-end assert on same observed edge")

# MC10: deterministic 256-frame tests by exact ratio/seed/profile and bad ratios.
t = MAIN_CASES[9]
for c in RATIOS:
    for seed in SEEDS:
        labels = profile_labels(c, seed)
        add(f"MC10.seed-{seed}.C{c}.frames256", "MC10", t, labels,
            f"seed {seed}, C={c}, 256 random frames of lengths 1..64",
            "independent golden cycle scoreboard drains all accepted frames")
    add(f"MC10.C{c}.symbol-rate", "MC10", t, profile_labels(c),
        f"configured C={c} cycle-to-symbol timing across every seed/profile",
        "C system clocks per bit are observed; only C=4 is nominal 10 Mb/s")
for profile in PROFILES:
    labels = profile_labels(profile=profile)
    add(f"MC10.profile-{profile}", "MC10", t, labels,
        f"seeded frame sequence with {profile} bounded inter-frame offer spacing",
        "valid/last remain stable until transfer; accepted frames are accounted")
t = INVALID_CASE
for c in (0, 1, 2, 3, 5, 6, 7):
    add(f"MC10.invalid-C{c}", "MC10", t, [NEGATIVE_LABEL],
        f"unsupported CLOCKS_PER_BIT={c}",
        "separate Verilator run fails and emits the RTL's documented $error")

# MC11: legal state-transition witnesses; explicit unapproved fault injection.
t = MAIN_CASES[10]
for suffix, stimulus in (
    ("tx-idle-first-second-final", "legal TX idle and half-state transitions"),
    ("tx-underrun-abort", "legal non-final underrun transition"),
    ("rx-valid-malformed-frame-end", "legal RX valid, malformed and inactive paths"),
):
    add(f"MC11.{suffix}", "MC11", t, all_native, stimulus,
        "public outputs witness the legal path without forcing internal state")
for c in RATIOS:
    add(f"MC11.C{c}.legal-transitions", "MC11", t, profile_labels(c),
        f"legal transition witness at C={c}",
        "normal inputs traverse the observable legal paths")
add("MC11.unused-default-state-fault-injection", "MC11", t,
    ["fault-injection-approval-pending"],
    "unused/default-state corruption is not part of legal stimulus",
    "requires explicit fault-injection approval; no forced internal state credited",
    status="BLOCKED", runtime_required=False,
    blocker="Not explicitly approved; no persistent state forcing or DUT corruption.")

# MS01/02 actual endpoint-6 adapter wrapper and internal codec loopback.
for bid, case, stimulus, assertion in (
    ("MS01.endpoint6-address", MMIO_CASES[0], "MMIO +8/+4 on endpoint 6",
     "response tag/address/endpoint and VC1 are checked"),
    ("MS01.low-bit-only-write", MMIO_CASES[0], "write low bit with upper 31 bits set",
     "exactly the low symbol is returned through RX FIFO"),
    ("MS01.zero-extended-read", MMIO_CASES[0], "read one-bit RX FIFO entry",
     "32-bit response contains only bit zero"),
    ("MS01.ordered-exactly-once", MMIO_CASES[0], "several asymmetric bits",
     "one response/decoded/consumed value per offered bit in order"),
    ("MS04.endpoint-tag-address-response-vc", MMIO_CASES[0], "packet response fields",
     "endpoint 6, request identity, address/tag and response VC1 asserted"),
):
    add(bid, "MS01", case, [MMIO_LABEL], stimulus, assertion,
        source=source_for("MS01"), level="native-SoC adapter")
for bid, case, stimulus, assertion in (
    ("MS02.tx-last-hardwired-final", MMIO_CASES[1], "repeated one-bit MMIO writes",
     "each codec transfer completes without underrun"),
    ("MS02.repeated-final-frame-idle", MMIO_CASES[1], "successive final frames",
     "frame boundary and fresh idle acceptance are observed"),
    ("MS02.rx-last-sample-frame-end", MMIO_CASES[1], "TX/RX loopback",
     "three valid decoded pulses, three frame-end pulses and no errors"),
    ("MS05.internal-loopback-no-external-drive", MMIO_CASES[1],
     "wrapper binds RX activity/line to TX enable/line",
     "actual decoded bits and frame ends are observed; wrapper has no PHY inputs"),
):
    add(bid, "MS02" if bid.startswith("MS02") else "MS05", case, [MMIO_LABEL],
        stimulus, assertion, source=source_for("MS02"),
        level="native-SoC adapter")
for bid, stimulus, assertion in (
    ("MS04.bad-local-address", "write to unsupported local offset +C",
     "BAD_ADDRESS response and no FIFO mutation"),
    ("MS04.bad-version", "packet with version 2",
     "BAD_PACKET response and no FIFO mutation"),
    ("MS04.reserved-nonzero", "packet with nonzero reserved payload",
     "BAD_PACKET response and no FIFO mutation"),
    ("MS04.reject-no-fifo-mutation", "read status after rejected requests",
     "TX/RX FIFOs remain empty"),
):
    add(bid, "MS04", MMIO_CASES[2], [MMIO_LABEL], stimulus, assertion,
        source=source_for("MS04"), level="native-SoC adapter")

for bid, case, stimulus, assertion in (
    ("MS03.tx-fifo-depth-full-drain",
     "test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation",
     "fill/drain depth-four TX FIFO under controlled sink backpressure",
     "full rejection preserves count; drained loopback bits match accepted order"),
    ("MS03.rx-fifo-depth-full-drain",
     "test_behavior_ms03_rx_fifo_natural_full_drop_and_ordered_drain",
     "natural codec loopback fills/drains depth-four RX FIFO",
     "retained bits remain ordered and offered count equals retained plus drops"),
    ("MS03.full-empty-errors-drop-saturation",
     "test_behavior_ms03_fifo_errors_and_saturating_drop_counter",
     "full/empty status/errors and nonbackpressurable RX drop saturation",
     "FIFO_FULL/FIFO_EMPTY responses and drop counter reaches and holds 0xffff"),
    ("MS03.simultaneous-rx-arrival-and-pop",
     "test_behavior_ms03_simultaneous_rx_arrival_and_mmio_pop",
     "same-edge stream arrival and MMIO RX pop",
     "old head is returned, new arrival remains queued, count is conserved"),
    ("MS03.backpressured-response-flits",
     "test_behavior_ms03_backpressured_response_flit_stability_and_order",
     "hold response header and payload while a second request is queued",
     "valid/data/header/VC remain stable and responses preserve request order"),
):
    add(bid, "MS03", case, [MMIO_LABEL], stimulus, assertion,
        source=source_for("MS03"), level="native-SoC adapter")

# Parent-owned real mesh evidence: keep contention and held-response reset
# separate so each architectural obligation closes only from its own testcase.
MESH_SOURCE = [
    f"{SOC}/soc_mesh.sv",
    f"{SOC}/soc_stream_mmio_endpoint.sv",
    "hw/soc/test/tb_soc_peripheral_mesh.sv",
    "hw/soc/test/test_soc_peripheral_mesh.py",
]
add(
    "MS04.mesh-contention-endpoint-ids", "MS04",
    "test_manchester_two_source_contention_and_identity",
    ["parent-real-mesh"],
    "two independent mesh sources contend while endpoint 6 services 32 writes",
    "response header/VC/source/destination/tag/address and exact bit order match",
    source=MESH_SOURCE, level="real SoC mesh",
)
add(
    "MS04.reset-held-response-fresh-service", "MS04",
    "test_manchester_reset_held_mesh_response_and_recovery",
    ["parent-real-mesh"],
    "reset mesh while a response is held, then issue a fresh request",
    "held transaction is cleared and fresh endpoint service succeeds after reset",
    source=MESH_SOURCE, level="real SoC mesh",
)
add("MS05.external-MAC-PHY-Ethernet-electrical", "MS05", None, [],
    "external Ethernet MAC/PHY, clock recovery, link pulses and electrical line",
    "not implemented in the selected RTL; no standards/interoperability assertion",
    source=[f"{CODEC}/README.md:4-20"],
    level="product-blocker", status="BLOCKED", runtime_required=False,
    blocker="Out of implemented codec scope; requires separate product implementation.")

registry = {
    "ip": IP,
    "generated_utc": datetime.now(timezone.utc).isoformat(),
    "plan": PLAN,
    "policy": POLICY,
    "contract_digest": CONTRACT_DIGEST,
    "bins": bins,
}

NATIVE_INPUTS = [
    f"{CODEC}/src/manch_10mbps_codec.sv",
    f"{CODEC}/test/tb_manch_10mbps_codec.sv",
    f"{CODEC}/test/Makefile",
    f"{CODEC}/test/test_manch_10mbps_codec.py",
    f"{CODEC}/test/Makefile.mmio",
    f"{CODEC}/test/test_manch_mmio_codec.py",
    f"{CODEC}/test/tb_manch_mmio_codec.sv",
    f"{CODEC}/test/Makefile.invalid",
    f"{CODEC}/test/test_invalid_parameters.py",
    f"{CODEC}/test/check_invalid_parameters.py",
    f"{CODEC}/test/prepare_verification.py",
    PLAN,
    POLICY,
    REGISTRY_REL,
    "tools/dev/wafer_shell.ps1",
    "tools/verification/ip_cocotb.py",
    "tools/verification/README.md",
    "asic/shell.nix",
]
MMIO_INPUTS = [
    f"{SOC}/soc_config_pkg.sv",
    f"{SOC}/soc_sync_fifo.sv",
    f"{SOC}/soc_packet_link_endpoint.sv",
    f"{SOC}/soc_stream_mmio_endpoint.sv",
    f"{CODEC}/src/manch_10mbps_codec.sv",
    f"{CODEC}/test/tb_manch_mmio_codec.sv",
    f"{CODEC}/test/Makefile.mmio",
    f"{CODEC}/test/test_manch_mmio_codec.py",
    f"{CODEC}/test/prepare_verification.py",
    PLAN,
    POLICY,
    REGISTRY_REL,
    "tools/dev/wafer_shell.ps1",
    "tools/verification/ip_cocotb.py",
    "tools/verification/README.md",
    "asic/shell.nix",
]
INVALID_INPUTS = [
    f"{CODEC}/src/manch_10mbps_codec.sv",
    f"{CODEC}/test/tb_manch_10mbps_codec.sv",
    f"{CODEC}/test/Makefile.invalid",
    f"{CODEC}/test/Makefile",
    f"{CODEC}/test/test_invalid_parameters.py",
    f"{CODEC}/test/check_invalid_parameters.py",
    f"{CODEC}/test/prepare_verification.py",
    PLAN,
    POLICY,
    REGISTRY_REL,
    "tools/dev/wafer_shell.ps1",
    "tools/verification/ip_cocotb.py",
    "tools/verification/README.md",
    "asic/shell.nix",
]


NIX_IDENTITY = (
    "set -euo pipefail; "
    "python3 --version; verilator --version; cocotb-config --version; "
    "g++ --version; iverilog -V; "
    "nix-shell --version; "
    "for x in verilator python3 g++ cocotb-config iverilog vvp make nix-shell; do "
    'p=$(command -v "$x"); r=$(readlink -f "$p"); '
    'printf "%s=%s\\n" "$x" "$r"; sha256sum "$r"; '
    'nix-store -q --deriver "$r"; done; '
    "sha256sum /workspace/asic/shell.nix"
)

def env_probe() -> list[str]:
    ps = (
        "$ErrorActionPreference='Stop'; "
        "$ci = & docker inspect deadhorse_mcu --format 'container={{.Id}} image={{.Image}}'; "
        "if ($LASTEXITCODE -ne 0) { exit 1 }; "
        "$ii = & docker image inspect wafer-space-gf180ns --format 'digest={{json .RepoDigests}}'; "
        "if ($LASTEXITCODE -ne 0) { exit 1 }; "
        "Write-Output $ci; Write-Output $ii; "
        f"& .\\tools\\dev\\wafer_shell.ps1 -Run '{NIX_IDENTITY}'; "
        "if ($LASTEXITCODE -ne 0) { exit 1 }"
    )
    return ["powershell", "-NoProfile", "-NonInteractive", "-Command", ps]


def cases_for(profile: str, cases: tuple[str, ...]) -> list[str]:
    return list(cases)


def create_spec(label: str, family: str, c: int | None = None,
                seed: int | None = None, profile: str | None = None) -> dict:
    if family == "native":
        run_tag = label
        command = (
            f"make -C {CODEC}/test SIM=verilator CLOCKS_PER_BIT={c} "
            f"SEED={seed} PROFILE={profile} RUN_TAG={run_tag} -j2 "
            "FRESH_BUILD=1 CODEC_VCD=1"
        )
        xml = f"{CODEC}/test/results/{run_tag}.xml"
        witness = f"tools/verification/runs/manch_10mbps_codec-witnesses/{run_tag}.json"
        expected = list(MAIN_CASES)
        required_bins = sorted(
            item["id"] for item in bins
            if item.get("runtime_required") and label in item.get("profiles", [])
            and any(case in expected for case in item["tests"])
        )
        return {
            "ip": IP, "label": label, "inputs": NATIVE_INPUTS,
            "source_roots": [f"{CODEC}/src", f"{CODEC}/test"],
            "include_dirs": [],
            "xmls": [xml], "expected_cases": expected,
            "command": ["powershell", "-NoProfile", "-NonInteractive", "-Command",
                        f".\\tools\\dev\\wafer_shell.ps1 -Run '{command}'"],
            "environment_probe": env_probe(), "timeout_seconds": 1800,
            "configuration": {
                "simulator": "verilator 5.046", "CLOCKS_PER_BIT": c,
                "seed": seed, "profile": profile, "clock_period_ns": 25,
                "trace": f"{CODEC}/test/sim_build/{run_tag}/trace.vcd",
                "max_make_jobs": 2, "independent_timeout_cycles": "frame-derived bounded",
            },
            "coverage_file": witness, "required_bins": required_bins,
        }
    if family == "icarus":
        command = (
            f"make -C {CODEC}/test SIM=icarus CLOCKS_PER_BIT=4 SEED=1 "
            f"PROFILE=always RUN_TAG={label} FRESH_BUILD=1 -j2"
        )
        return {
            "ip": IP, "label": label, "inputs": NATIVE_INPUTS,
            "source_roots": [f"{CODEC}/src", f"{CODEC}/test"],
            "include_dirs": [], "xmls": [f"{CODEC}/test/results/{label}.xml"],
            "expected_cases": list(MAIN_CASES),
            "command": ["powershell", "-NoProfile", "-NonInteractive", "-Command",
                        f".\\tools\\dev\\wafer_shell.ps1 -Run '{command}'"],
            "environment_probe": env_probe(), "timeout_seconds": 1800,
            "configuration": {
                "simulator": "icarus 13.0", "CLOCKS_PER_BIT": 4,
                "seed": 1, "profile": "always", "clock_period_ns": 25,
                "cross_simulator_only": True, "max_make_jobs": 2,
            },
            "coverage_file": f"tools/verification/runs/manch_10mbps_codec-witnesses/{label}.json",
            "required_bins": sorted(
                item["id"] for item in bins
                if item.get("runtime_required") and label in item.get("profiles", [])
                and any(case in MAIN_CASES for case in item["tests"])
            ),
        }
    if family == "negative":
        command = (
            f"make -C {CODEC}/test -f Makefile.invalid SIM=verilator "
            f"RUN_TAG={label} FRESH_BUILD=1 -j2"
        )
        cases = [INVALID_CASE]
        return {
            "ip": IP, "label": label, "inputs": INVALID_INPUTS,
            "source_roots": [f"{CODEC}/src", f"{CODEC}/test"],
            "include_dirs": [], "xmls": [f"{CODEC}/test/results/{label}.xml"],
            "expected_cases": cases,
            "command": ["powershell", "-NoProfile", "-NonInteractive", "-Command",
                        f".\\tools\\dev\\wafer_shell.ps1 -Run '{command}'"],
            "environment_probe": env_probe(), "timeout_seconds": 1800,
            "configuration": {
                "simulator": "verilator 5.046", "valid_wrapper_C": 4,
                "invalid_CLOCKS_PER_BIT": [0, 1, 2, 3, 5, 6, 7],
                "expected": "each nested simulator terminates nonzero with $error",
                "max_make_jobs": 2,
            },
            "coverage_file": f"tools/verification/runs/manch_10mbps_codec-witnesses/{label}.json",
            "required_bins": sorted(
                item["id"] for item in bins if item.get("runtime_required")
                and label in item.get("profiles", [])
                and any(case in cases for case in item["tests"])
            ),
        }
    command = (
        f"make -C {CODEC}/test -f Makefile.mmio SIM=verilator "
        f"SEED=1 PROFILE=deployed RUN_TAG={label} FRESH_BUILD=1 CODEC_VCD=1 -j2"
    )
    return {
        "ip": IP, "label": label, "inputs": MMIO_INPUTS,
        "source_roots": [f"{CODEC}/src", f"{CODEC}/test"],
        "include_dirs": [], "xmls": [f"{CODEC}/test/results/{label}.xml"],
        "expected_cases": list(MMIO_CASES),
        "command": ["powershell", "-NoProfile", "-NonInteractive", "-Command",
                    f".\\tools\\dev\\wafer_shell.ps1 -Run '{command}'"],
        "environment_probe": env_probe(), "timeout_seconds": 1800,
        "configuration": {
            "simulator": "verilator 5.046", "CLOCKS_PER_BIT": 4,
            "endpoint_id": 6, "base_address": "0x40004000",
            "DATA_W": 1, "FIFO_DEPTH": 4, "tx_last": 1,
            "binding": "actual endpoint + codec; internal digital loopback",
            "trace": f"{CODEC}/test/sim_build/{label}/trace.vcd",
            "max_make_jobs": 2,
        },
        "coverage_file": f"tools/verification/runs/manch_10mbps_codec-witnesses/{label}.json",
        "required_bins": sorted(
            item["id"] for item in bins if item.get("runtime_required")
            and label in item.get("profiles", [])
            and any(case in MMIO_CASES for case in item["tests"])
        ),
    }


VERIFY.mkdir(parents=True, exist_ok=True)
(ROOT / REGISTRY_REL).write_text(
    json.dumps(registry, indent=2, sort_keys=True) + "\n", encoding="utf-8"
)
specs = []
for c in RATIOS:
    for seed in SEEDS:
        for profile in PROFILES:
            label = f"verilator-c{c}-s{seed}-{profile}"
            specs.append((label, "native", c, seed, profile))
specs.extend(((ICARUS_LABEL, "icarus", 4, 1, "always"),
              (NEGATIVE_LABEL, "negative", None, None, None),
              (MMIO_LABEL, "mmio", 4, 1, "deployed")))
for label, family, c, seed, profile in specs:
    spec = create_spec(label, family, c, seed, profile)
    spec_path = VERIFY / f"{IP}-{label}-spec.json"
    spec_path.write_text(json.dumps(spec, indent=2, sort_keys=True) + "\n",
                         encoding="utf-8")
print(json.dumps({
    "registry": REGISTRY_REL,
    "atomic_bins": len(bins),
    "specs": len(specs),
    "labels": [label for label, *_ in specs],
}, indent=2))
