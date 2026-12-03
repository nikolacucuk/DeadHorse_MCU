# Manchester codec verification status - 2026-11-17

This is a historical snapshot of saved reports, not a fresh regression or sign-off. No Cocotb or formal jobs were rerun, and source freshness was not checked. See the [workspace verification snapshot](../../../../docs/ip-verification-snapshot-2026-11-17.md#manch_10mbps_codec) for the cross-IP view and cleanup record.

## Saved results

| XML reports | Passed | Failed | Errors | Skipped | Text logs |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 102 | 960 | 84 | 0 | 14 | 0 |

Counts are testcase observations, not distinct tests: profiles, seeds, debug retries, and copied reports can repeat a case. Historical failures are retained even if another run passed. Console-only results are separate from XML counts.

## Formal verification and blockers

Historical notes record 11/11 Cocotb smoke cases and `safety` PASS with an undriven-clock warning on 2026-11-16. No local raw SBY verdict was found for the codec, and the cover result is unconfirmed. This is digital codec evidence only; those local notes are not part of publication.

## Testcase results

| Testcase | Pass | Fail | Error | Skip |
| --- | ---: | ---: | ---: | ---: |
| `test_invalid_parameters.test_arch_doc_mc10_invalid_parameter_builds_fail` | 3 | 0 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` | 83 | 8 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` | 83 | 8 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` | 83 | 8 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` | 84 | 7 | 0 | 0 |
| `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` | 84 | 7 | 0 | 0 |
| `test_manch_mmio_codec.test_behavior_ms01_mmio_bit_push_loopback_and_rx_pop` | 6 | 0 | 0 | 2 |
| `test_manch_mmio_codec.test_behavior_ms02_endpoint6_final_frames_and_idle_recovery` | 6 | 0 | 0 | 2 |
| `test_manch_mmio_codec.test_behavior_ms03_backpressured_response_flit_stability_and_order` | 4 | 0 | 0 | 2 |
| `test_manch_mmio_codec.test_behavior_ms03_fifo_errors_and_saturating_drop_counter` | 3 | 2 | 0 | 1 |
| `test_manch_mmio_codec.test_behavior_ms03_rx_fifo_natural_full_drop_and_ordered_drain` | 4 | 0 | 0 | 2 |
| `test_manch_mmio_codec.test_behavior_ms03_simultaneous_rx_arrival_and_mmio_pop` | 4 | 0 | 0 | 2 |
| `test_manch_mmio_codec.test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation` | 3 | 2 | 0 | 1 |
| `test_manch_mmio_codec.test_behavior_ms04_invalid_mmio_requests_have_no_fifo_side_effect` | 6 | 0 | 0 | 2 |

### Failed or errored XML observations

- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/dev-c4-s1-always-2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/dev-c4-s1-always-2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/dev-c4-s1-always-2.xml`
- **FAIL** `test_manch_mmio_codec.test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation` - `hw/ip/manch_10mbps_codec/test/results/ms03-debug.xml`
- **FAIL** `test_manch_mmio_codec.test_behavior_ms03_fifo_errors_and_saturating_drop_counter` - `hw/ip/manch_10mbps_codec/test/results/ms03-debug2.xml`
- **FAIL** `test_manch_mmio_codec.test_behavior_ms03_tx_fifo_fill_full_reject_and_drain_conservation` - `hw/ip/manch_10mbps_codec/test/results/ms03-dev.xml`
- **FAIL** `test_manch_mmio_codec.test_behavior_ms03_fifo_errors_and_saturating_drop_counter` - `hw/ip/manch_10mbps_codec/test/results/ms03-dev.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc01_reset_idle_and_phase_restart` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc02_final_symbol_polarity_and_idle` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc03_pair_matrix_and_lengths` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc04_early_boundary_late_and_abort_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc05_rx_fixed_timestamp_golden_cells` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc06_sample_only_malformed_recovery` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc07_activity_fall_truncation_phase_matrix` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc08_empty_activity_reset_and_new_frame` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc09_independent_duplex_events` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc10_seeded_256_frames_per_parameter` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`
- **FAIL** `test_manch_10mbps_codec.test_arch_doc_mc11_legal_state_transition_witnesses` - `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`

<details>
<summary>Saved XML sources and per-file counts (P/F/E/S)</summary>

- `hw/ip/manch_10mbps_codec/test/results/dev-c12-check.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c16-check.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-finaldev.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-postfreezecheck.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-s1-always-2.xml`: 8/3/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-s1-always-3.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-s7-stall1-1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-vcd.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c4-wave.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-c8-check.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-icarus-c4-check.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-mmio-vcd.xml`: 3/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-mmio-verilator-2.xml`: 3/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-negative-cocotb.xml`: 1/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/dev-negative.xml`: 1/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/icarus-c4-s1-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/ms03-debug.xml`: 0/1/0/7
- `hw/ip/manch_10mbps_codec/test/results/ms03-debug2.xml`: 7/1/0/0
- `hw/ip/manch_10mbps_codec/test/results/ms03-dev.xml`: 6/2/0/0
- `hw/ip/manch_10mbps_codec/test/results/ms03-finalcheck.xml`: 8/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/ms03-sat-debug.xml`: 1/0/0/7
- `hw/ip/manch_10mbps_codec/test/results/negative-c0.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/negative-c1.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/negative-c2.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/negative-c3.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/negative-c5.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/negative-c6.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/negative-c7.xml`: 0/11/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s1-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s1-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s1-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s1-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s1-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s1-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s12345-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s12345-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s12345-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s12345-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s12345-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s12345-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s7-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s7-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s7-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s7-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s7-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c12-s7-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s1-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s1-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s1-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s1-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s1-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s1-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s12345-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s12345-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s12345-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s12345-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s12345-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s12345-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s7-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s7-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s7-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s7-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s7-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c16-s7-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s1-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s1-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s1-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s1-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s1-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s1-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s12345-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s12345-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s12345-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s12345-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s12345-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s12345-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s7-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s7-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s7-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s7-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s7-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c4-s7-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s1-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s1-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s1-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s1-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s1-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s1-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s12345-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s12345-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s12345-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s12345-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s12345-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s12345-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s7-alternating.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s7-always.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s7-random.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s7-stall1.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s7-stall64.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-c8-s7-stall8.xml`: 11/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-mmio.xml`: 8/0/0/0
- `hw/ip/manch_10mbps_codec/test/results/verilator-negative-config.xml`: 1/0/0/0

</details>
