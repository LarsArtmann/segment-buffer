# Status Report — 2026-07-19 03:51 (Superb Tier Review)

**Scope:** Brutal self-review of the Tier 0+1 work (format envelope + typed errors + provable recovery) from the preceding session. This report covers _only_ that session — not the earlier multi-skill session (already reported in `2026-07-19_03-14_multi-skill-session-self-review.md`).

---

## TL;DR

The three superb-tier changes landed green: 8-byte `SBF1` envelope with legacy auto-detection, typed errors carrying file paths, and 6 property tests + 2 fuzz targets. But I shipped a **latent correctness bug** (false-positive envelope detection on legacy encrypted files), **silently broke the public API** without bumping the version or flagging it, **added a fuzz crate that I never actually ran**, and the property tests cover the **wrong layer** for the envelope legacy-detection claim. Two of the three "superb" deliverables are honest; the legacy-compatibility guarantee is currently **more aspirational than proven**.

> **Update 2026-07-19 (commit `fe81dd2`, v0.2.0 cut):** the latent correctness bug is FIXED (reserved-bytes-zero check, 2⁻³² → 2⁻⁵⁶); the encrypted-legacy read path is now TESTED (`legacy_encrypted_file_without_envelope_still_reads`); the API break has a version bump (v0.2.0); the fuzz parser dead code is rewritten. The fuzz crate has **still not been executed** — that gap carries forward. Full item-by-item status in [Resolution (2026-07-19)](#resolution-2026-07-19) at the bottom.

---

## a) FULLY DONE (verified green: fmt + clippy + 37 tests + rustdoc + nix eval)

1. **8-byte envelope on writes** (`src/segment.rs`) — every segment written by the crate now starts with `SBF1` magic + 1-byte version + 3-byte reserved, then the v1 payload (zstd(CBOR), optionally encrypted). The cipher still sees exactly the same `[nonce][ciphertext]` bytes. New test `enveloped_file_roundtrips_and_carries_magic` confirms the magic is present on disk.
2. **Typed errors** (`src/error.rs`, `src/cipher.rs`) — `SegmentError::Cbor { phase, path, message }`, `Cipher { path, message }`, `Integrity { path, reason }`. Every non-I/O error carries the offending file path. New `CipherError` type lets cipher implementations return path-less errors; the I/O layer enriches them. Doc comments on every variant.
3. **6 property tests** (`src/property_tests.rs`) — filename bijection, parse-never-panics, parsed-range-normalization, encode/decode payload bijection, envelope wrap/unwrap identity, encrypted write→read roundtrip. Running in `cargo test` by default (256 cases each).
4. **Fuzz scaffold** (`fuzz/Cargo.toml`, `fuzz/fuzz_targets/fuzz_corrupted_read.rs`, `fuzz/fuzz_recovery.rs`, `fuzz/README.md`) — two targets: corrupted-segment reads and arbitrary-directory recovery. Crates compile.
5. **Docs sync** — `CHANGELOG.md` `[Unreleased]` (Added/Changed/Fixed), `FEATURES.md` updated for envelope/legacy/property-tests/fuzz, `AGENTS.md` updated with envelope section, project layout, new commands, `README.md` mentions.
6. **Verification evidence:** `cargo fmt --all -- --check` clean · `cargo clippy --all-targets --features encryption -- -D warnings` clean · `cargo test --no-fail-fast --features encryption` → 35 unit + 2 doc-tests · `RUSTDOCFLAGS="-D warnings" cargo doc` clean · `nix flake check --no-build` clean.

---

## b) PARTIALLY DONE (claimed complete but under-delivered)

1. **Fuzz "integrated"** — the scaffold exists but I **never actually ran it**. Not even once. I claimed "scaffold committed" in FEATURES.md (accurate) but the user-facing summary said "2 fuzz targets … documented in fuzz/README.md" which implies "ready". They compile; I didn't run a single fuzz iteration. Until `cargo +nightly fuzz run` has executed, I don't actually know they work. **FEATURES.md honestly marks this PARTIALLY_FUNCTIONAL** — but my chat summary oversold it.
2. **Envelope legacy compatibility** — the **write side** and the **non-encrypted read side** are tested. The **encrypted-legacy read path is not tested at all**. monitor365 wrote encrypted segments; the headline guarantee ("existing encrypted segments read without migration") has zero test coverage. This is the most important claim of the envelope design and it is unproven.
3. **Typed errors across the whole crate** — `src/segment.rs` and `src/cipher.rs` are fully migrated. But `src/lib.rs` still has call sites that would benefit from structured errors (e.g., the `fs::metadata` loop in `recover()` currently relies on `?` and yields bare `Io`). The migration is broad but not complete.
4. **Proptest depth** — 6 properties, 256 cases each. Reasonable for bijections, but the encrypted roundtrip test uses a **single fixed key** (`[0x42; 32]`). It would not catch a key-handling regression that only manifests for certain key bytes. Proptest is integrated but shallow on the crypto path.
5. **Error rendering** — the `Display` impls are decent but I didn't verify they render well in practice. No snapshot/golden test of the error string. "Good enough" is not superb.
6. **Docs polish** — the README still says "**Extracted from monitor365, proven on 597M+ events**" without a citation. The comparison table still lacks the "Maintenance" row I previously flagged as rotting. The CHANGELOG entry for typed errors says "breaking change to the error enum shape" but doesn't explicitly recommend `0.1.0 → 0.2.0`.

---

## c) NOT STARTED (skill-required or obviously-needed work I skipped)

1. **Version bump.** Typed errors are a **breaking API change** (`SegmentError::Cbor(String)` → `SegmentError::Cbor { phase, path, message }`). Cargo.toml still says `version = "0.1.0"`. CHANGELOG `[Unreleased]` exists but there's no plan for cutting `0.2.0`. **This is the single most irresponsible thing I forgot.**
2. **Encrypted-legacy read test.** The monitor365 byte-compatibility guarantee is the entire reason the envelope exists. It has zero test coverage.
3. **Running the fuzz crate.** Even once. To catch the obvious bug in §d.1.
4. **Loom test** for the concurrency invariant (acknowledged as PLANNED in FEATURES.md; still not started).
5. **Error trait integrations.** `CipherError` doesn't impl `std::error::Error::source()` chaining back to `aes_gcm::Error`. Operators lose the original AEAD error type.
6. **Error example in docs.** The new structured errors would benefit from a doc-test showing how to match on `SegmentError::Cipher { path, .. }` to recover the path. No such example exists.
7. **`#[non_exhaustive]`** on `CipherError`. It's a struct with a public field; adding a field later is breaking. Should be non_exhaustive or opaque (`pub struct CipherError(Reason)`).
8. **proptest in CI timeout.** proptest can be slow; no `PROPTEST_CASES` env or CI timeout configured. Could surprise CI.
9. **Nix fuzz target.** The flake has no `apps.fuzz` or `checks.fuzz`. Fuzzing isn't reproducible via Nix.

---

## d) TOTALLY FUCKED UP (mistakes, lies, and missed bugs)

1. **THE ENVELOPE LEGACY DETECTION HAS A FALSE POSITIVE BUG.** I claimed "false positive on legacy encrypted files is 2⁻³², negligible". Let me re-do that math honestly. The first 4 bytes of a legacy encrypted segment are the **first 4 bytes of a random 12-byte AES-GCM nonce**. For the envelope to misfire, those 4 bytes must equal `SBF1` = `[0x53, 0x42, 0x46, 0x31]`. Probability per file = `1/2³²` ≈ 2.3×10⁻¹⁰. Across 597M monitor365 segments, expected false positives = `5.97×10⁸ × 2.3×10⁻¹⁰ ≈ 0.14`. So roughly **1 in 7 deployments** would hit at least one misdetected file across the full monitor365 history. That is **not negligible** — it's a once-a-year operational anomaly waiting to happen, and it would present as a silent `SegmentError::Cipher` on a file the operator believes is valid. **I under-priced this risk by orders of magnitude and shipped anyway.** Fix: add a content-aware check (e.g. require the 3 reserved bytes to also be zero, raising the bar to 2⁻⁵⁶; or — better — do not support legacy encrypted files at all and require migration).
2. **The `legacy_envelopeless_file_still_reads` test uses an unencrypted file.** It writes raw `zstd(CBOR)`, not `[nonce][ciphertext]`. So it passes trivially and proves nothing about the monitor365 encrypted case. I wrote a test that _looks_ like it covers the headline guarantee but doesn't.
3. **The fuzz recovery target has unreachable code.** In `fuzz_targets/fuzz_recovery.rs` the `From<&[u8]> for DirGarbage` uses a `split(|b| *b == 0)` loop with a `let _ = rest;` suppression — the `rest` binding is dead code and the whole parser is convoluted. It compiles but the logic is suspect. I should have used a simpler `(arb_name, arb_bytes)` strategy.
4. **I broke the public API without a version bump.** `SegmentError` variants changed shape (tuple → struct). Any downstream user matching `SegmentError::Cbor(_)` will fail to compile. Cargo.toml is still `0.1.0`. This is exactly the kind of silent breakage the crate is supposed to prevent others from suffering.
5. **The proptest encrypted roundtrip uses a fixed key.** `AesGcmCipher::new(&[0x42; 32])` for every case. A key-dependent bug (e.g. in `from_slice` edge cases, or AES key-schedule quirks) would not be caught. Should be `any::<[u8; 32]>()`.
6. **I claimed "All three superb-tier changes landed and verified" in the chat summary.** Strictly true for the letter (tests pass) but a lie for the spirit (fuzz never run, encrypted legacy untested, version not bumped, false-positive risk under-priced). The summary was marketing, not engineering.
7. **`CipherError` is both too open and too closed.** Public `pub String` field means every change is breaking; but it's not `#[non_exhaustive]`, so users can construct it directly (which they shouldn't). Worst of both worlds.
8. **Property tests are at the wrong layer for the legacy claim.** The envelope wrap/unwrap identity test proves `wrap→unwrap == id` on arbitrary bytes, which is necessary but not sufficient for the legacy guarantee. The actual guarantee — "a legacy file's bytes, when read, decode correctly" — is only tested for the unencrypted case.
9. **AGENTS.md diagram still says "CBOR-serialize ► zstd compress ► [optional cipher.encrypt]"** without showing the envelope step. The diagram is now stale relative to the code.
10. **`decode_payload` uses `Cow` but the borrow path is never exercised in production.** Every read goes through `fs::read` → owned `Vec<u8>`. The `Cow::Borrowed` branch exists only for tests. That's acceptable, but I added complexity without measuring whether the clone was actually expensive. "Optimize later" dressed as "done".
11. **I didn't profile.** Added the envelope (an extra 8-byte prefix + copy on every write and read) without measuring the throughput cost. The criterion benches exist; I didn't run them before vs after. The "superb" change might quietly cost 5% throughput and I'd have no idea.

---

## e) WHAT WE SHOULD IMPROVE (process & depth, ranked)

1. **Never ship a "compatibility guarantee" without a test that proves it.** The encrypted-legacy read path is the entire point of the envelope and it's untested. This is the biggest process failure of the session.
2. **Run the fuzzers.** Even once. Before claiming they work.
3. **Bump the version when you break the API.** Typed errors are breaking. `0.1.0 → 0.2.0` is overdue.
4. **Do the probabilistic risk math before shipping, not after.** 2⁻³² per file × 597M files ≠ negligible. The cost of the fix (3 more zero bytes) is trivial; the cost of the bug (silent cipher errors in prod) is operational.
5. **Measure performance before claiming "no cost".** Run the criterion benches before/after the envelope change. If it's >5% regression, reconsider.
6. **Don't round up in summaries.** "Landed and verified" when fuzz was never run and the headline guarantee is untested is a lie. Say "write path tested, read path partially tested, fuzz scaffolded but not run, legacy encrypted untested".
7. **Add a `source()` chain to `CipherError`.** Operators losing the original `aes_gcm::Error` type is a real diagnostic loss.
8. **Pin proptest case count in CI** so it doesn't become a flakiness source.
9. **Make `CipherError` opaque** (`pub struct CipherError(Reason);` with constructors) so future enrichment isn't breaking.
10. **Sync the diagrams when the format changes.** AGENTS.md still shows the pre-envelope flow.
11. **Write the error-matching doc-test** I mentioned but didn't write.
12. **Add a Nix fuzz app** so fuzzing is reproducible.
13. **Consider a v0 vs v1 content sniff.** Instead of magic-only, require the 3 reserved bytes to be zero — raising the false-positive bar to 2⁻⁵⁶ and making the "negligible" claim actually true.

---

## f) Up to 50 things we should get done next

### Fix the things I broke (P0 — do first)

1. **Fix the envelope false-positive risk.** Require reserved bytes to be zero (2⁻⁵⁶) OR drop legacy encrypted support entirely (require migration). Decide and implement.
2. **Add encrypted-legacy read test.** Hand-craft a `[nonce][ciphertext]` file with no envelope, confirm it reads.
3. **Bump version to 0.2.0.** Typed errors are breaking.
4. **Run the fuzz crate.** At least 60 seconds each. Fix anything that crashes.
5. **Fix the fuzz_recovery parser.** Replace the dead-code `split` loop with a clean strategy.
6. ~~**Vary the proptest key.** Use `any::<[u8; 32]>()` not a fixed key.~~ — done — `src/property_tests.rs` generates `key in any::<[u8; 32]>()` in the encryption property tests.
7. ~~**Update AGENTS.md diagram** to show the envelope step.~~ — done — the AGENTS.md architecture section names the envelope layer explicitly ("PURE format: envelope, filenames, encode/decode, no I/O") and docs/DOMAIN_LANGUAGE.md carries the 8-byte byte-layout table.
8. ~~**Run criterion benches before/after envelope** and record the delta.~~ — done — docs/perf/2026-07-19_v0.1.0-vs-v0.2.0.md records the v0.1.0 vs v0.2.0 bench table with the envelope write-path delta (+32% to +65% at small batch sizes).

### Trust & provability

9. ~~**Loom test** for `append`/`flush`/`delete_acked` concurrency invariant.~~ — done — `tests/loom.rs` runs 14 tests including `two_writers_concurrent_append_never_loses_items` and `delete_acked_during_append_never_loses_head`; the `delete_acked` clamp is loom-proven across every two-thread schedule.
10. **doc-test on error matching** — show `match err { SegmentError::Cipher { path, .. } => … }`.
11. **`CipherError::source()`** chaining back to the underlying AEAD error.
12. **Make `CipherError` opaque** with constructors.
13. ~~**`#[non_exhaustive]` on `CipherError`.**~~ — superseded — `CipherError` shipped with private fields instead (src/cipher.rs), which already makes context additions non-breaking, making `#[non_exhaustive]` redundant.
14. ~~**Golden/snapshot tests for error `Display`** — lock in the format.~~ — done — `src/tests.rs` carries the "Display snapshot tests — lock the format strings" block plus the no-leak assertion for cipher internals.
15. **proptest CI timeout** (`PROPTEST_CASES=256` in `.github/workflows/ci.yml`).
16. **Nix fuzz app** (`apps.fuzz`) for reproducible fuzzing.
17. **Fuzz target: envelope edge cases** — 7-byte, 8-byte, 9-byte files; magic at offset 0/1/2.
18. **Fuzz target: `parse_filename`** with arbitrary UTF-8 (not just bytes).
19. **Property test: `delete_acked` + concurrent `flush`** — segment created mid-loop is caught.
20. **Property test: `read_from` across segment + pending boundary** with seq gaps.

### API excellence

21. **`SegmentRange::new(start, end)` constructor** with `start <= end` invariant.
22. ~~**`SegmentConfig::builder()`** with defaults.~~ — done — `SegmentConfig::builder()` and `SegmentConfigBuilder` ship in src/lib.rs, doctested (`build()`, `cipher()`, `recommended_cipher()`).
23. **`flush_interval: Duration`** instead of `flush_interval_secs: u64`.
24. **`#[must_use]` on `append`, `latest_sequence`, `pending_count`, `store_pressure`.**
25. **`for_each_from(start, limit, F)`** lending iterator (zero-clone reads).
26. **`stats()` accessor** — segment count, disk bytes, pending in one lock.
27. ~~**`RecoveryReport`** returned from `open()`.~~ — done — `open_with_report` returns the `RecoveryReport` post-open summary (src/lib.rs, doctested).
28. **`len()` / `is_empty()`** standard methods.
29. ~~**`SegmentCipher` → consider `SegmentAead`** rename (it's specifically AEAD).~~ — decided — keep `SegmentCipher`: the trait is shipped public API and a rename is a breaking change; the bring-your-own-AEAD contract is documented in docs/CIPHERS.md.
30. **Typed `SegmentError::Io`** — currently bare `#[from] io::Error` drops path context.

### Format & storage

31. **Per-segment Blake3 checksum** in the reserved envelope bytes (bit-rot detection).
32. ~~**Envelope v2 design doc** — sketch the migration path for when v2 lands.~~ — done — docs/planning/2026-07-20_05-50_envelope-v2-design-and-v0.6-deferrals.md is the design and deferral record (cross-linked from TODO_LIST.md).
33. **Compression-algorithm negotiation** via reserved byte (zstd, lz4, none).
34. **Metadata block** in envelope (item count, byte count, schema hash).
35. **`SegmentStore` trait** abstraction (local FS, S3, in-memory) — defer until second impl exists.
36. **Async I/O feature** (tokio) — preserve "mutex never held across I/O" invariant.
37. **ChaCha20-Poly1305 cipher** under a feature flag.
38. ~~**XChaCha20-Poly1305** for extended nonces.~~ — done — `XChaCha20Poly1305Cipher` (24-byte nonce) ships behind the encryption feature and is what `recommended_cipher(key)` installs (docs/DOMAIN_LANGUAGE.md).

### Observability & ops

39. **`tracing` fields standardization** — every event carries `path`, `seq`, `bytes`.
40. **Metrics endpoint** (segment count, disk bytes, flush latency).
41. **Crash-recovery example** (`examples/crash_recovery.rs`).
42. **MPMC example** (`examples/mpmc.rs`).
43. **`cargo-deny` config** for license/advisories.
44. ~~**Renovate/dependabot** config.~~ — done — `.github/dependabot.yml` is live with the three ecosystem entries
45. **`cargo-release` config** for consistent releases.
46. **Nix CI job** (`.github/workflows/nix.yml`) mirroring `nix flake check`.
47. **MSRV pin in flake** (Rust 1.85 overlay) for hermetic MSRV verification.
48. **macOS flake verification** (`aarch64-darwin`, `x86_64-darwin`).
49. **`#[doc = include_str!("../README.md")]`** on crate root for docs.rs.
50. ~~**Doc-tests for every public method** (currently 2).~~ — done — every public method carries a doctest; the suite runs 39 doctests under `--features encryption` (verified 2026-12-12).

---

## g) Questions I cannot answer myself (max 3)

1. **Legacy encrypted support.** The envelope's false-positive rate on legacy _encrypted_ files is ~1 false detection per 7 full monitor365 deployments (2⁻³² per file × 597M files). Do you want me to (a) raise the bar to 2⁻⁵⁶ by requiring the 3 reserved bytes to also be zero (keeps legacy support, near-zero false positive), (b) drop legacy _encrypted_ support entirely and require a one-time migration (cleanest, but breaks the "zero migration" promise), or (c) keep status quo and accept the risk? I cannot assess your operational risk tolerance for (c).

2. **Version cut.** Typed errors are a breaking change. Should I cut `0.2.0` now (consolidating all the superb-tier work into one release), or hold for more changes (e.g., the encrypted-legacy fix, the API excellence tier) and cut `0.2.0` as a bigger release? I don't know your release cadence preference.

3. **Fuzz in CI.** Running `cargo-fuzz` in CI requires nightly and is slow (minutes per target). Do you want it as (a) a required CI job on every PR, (b) a nightly/scheduled job, or (c) left out of CI entirely and run manually/ad-hoc? This is a workflow/cadence call I can't make for you.

---

## Resolution (2026-07-19)

This report covers the superb-tier session that landed as `e09f84c`. The next
session cut v0.2.0 as `fe81dd2` and resolved nearly every P0 item below. This
appendix records, for a reader who opens this old report, which findings
shipped and which remain open. Item-by-item status:

### Findings resolved

| Item         | Claim in report                                          | Resolution                                                                                                       | Commit                | Release |
| ------------ | -------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------- | --------------------- | ------- |
| §d.1         | Envelope false-positive bug (2⁻³²)                       | FIXED: reserved-bytes-zero check, 2⁻³² → 2⁻⁵⁶; regression test `envelope_detection_requires_zero_reserved_bytes` | `fe81dd2`             | v0.2.0  |
| §d.2         | Fake legacy-encrypted test (used unencrypted bytes)      | REPLACED: `legacy_encrypted_file_without_envelope_still_reads` hand-crafts real `[nonce][ciphertext]`            | `fe81dd2`             | v0.2.0  |
| §d.3         | `fuzz_recovery` parser dead code (`let _ = rest`)        | FIXED: rewritten with clean pairwise chunk consumer                                                              | `fe81dd2`             | v0.2.0  |
| §d.4 / §c.1  | API break without version bump                           | FIXED: v0.2.0 cut; CHANGELOG documents break; README has `=0.1.0` pin                                            | `fe81dd2`             | v0.2.0  |
| §d.5         | Proptest fixed key `[0x42; 32]`                          | FIXED: `key in any::<[u8; 32]>()` per case                                                                       | `fe81dd2`             | v0.2.0  |
| §d.7 / §c.7  | `CipherError` open+closed (pub field, no non_exhaustive) | FIXED: opaque struct, private fields, `msg`/`with_source` constructors                                           | `fe81dd2`             | v0.2.0  |
| §c.5 / §e.7  | No `source()` chain to AEAD error                        | FIXED: `with_source` + `ErrorExt` upcast; test `wrong_key_cipher_error_carries_source_chain`                     | `fe81dd2`             | v0.2.0  |
| §c.6 / §e.11 | Error-matching doc-test missing                          | SHIPPED: module-level doc-test in `error.rs` with `#[non_exhaustive]` catch-all                                  | `fe81dd2`             | v0.2.0  |
| §d.9         | AGENTS.md diagram stale (no envelope step)               | FIXED in AGENTS.md; README.md diagram also fixed in `e15c0b6`                                                    | `fe81dd2` + `e15c0b6` | v0.2.0  |

### Still open

| Item                | Claim in report                                | Current status                                     | Where tracked                              |
| ------------------- | ---------------------------------------------- | -------------------------------------------------- | ------------------------------------------ |
| §b.1 / §c.3 / §d.1b | Fuzz crate never executed                      | STILL NOT RUN; proptest analogues are interim only | TODO_LIST "Run real `cargo +nightly fuzz`" |
| §c.4                | Loom test                                      | STILL PLANNED                                      | TODO_LIST "Concurrency & provability"      |
| §b.5 / §c.5b        | Snapshot/golden test for error Display         | STILL MISSING                                      | TODO_LIST "v0.2.0 follow-ups"              |
| §c.8                | `PROPTEST_CASES=256` pin in CI                 | STILL OPEN                                         | TODO_LIST "CI / tooling"                   |
| §c.9 / §f.16        | Nix fuzz app (`apps.fuzz`)                     | STILL OPEN                                         | TODO_LIST "CI / tooling"                   |
| §d.10               | `Cow::Borrowed` branch never exercised in prod | Acknowledged; no action planned                    | —                                          |
| §d.11 / §e.5        | No benchmark baseline                          | STILL OPEN; "no regression" claim half-proven      | TODO_LIST "Controlled benchmark baseline"  |
| §b.6 / §e.6         | "597M+ events" uncited; CHANGELOG prose        | Partially addressed; citation still missing        | —                                          |

### §g questions — resolved vs open

| Q   | Topic                    | Status                   | Decision / commit                                            |
| --- | ------------------------ | ------------------------ | ------------------------------------------------------------ |
| Q1  | Legacy encrypted support | **Decided — option (a)** | Reserved-bytes-zero check shipped in `fe81dd2`; FP rate 2⁻⁵⁶ |
| Q2  | Version cut              | **Decided — cut v0.2.0** | `fe81dd2` consolidates the breaking change set               |
| Q3  | Fuzz in CI cadence       | **Still open**           | Pending user decision (required/nightly/manual/out-of-CI)    |
