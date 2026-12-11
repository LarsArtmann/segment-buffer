# AGENTS.md

Concise, enduring context for working in `segment-buffer`. Read once,
internalize. Deep detail lives in `docs/` — pointers below say where.

## What this is

A single-crate **Rust library** (not a binary): `SegmentBuffer<T>` — a
high-throughput **local buffer for cloud sync**. Single-process by design.
Spools in-memory batches to zstd-compressed CBOR segment files with
ack-based deletion, filename-based crash recovery, configurable durability,
and optional encryption. Generic over
`T: Serialize + DeserializeOwned + Clone + Send`. Extracted from monitor365.
The cloud is the durable layer; this crate is the local throughput buffer in
front of it.

## Single-process invariant (enforced since v0.5.0)

**One owner process per buffer directory.** Threads inside that process are
supported (MPMC via `parking_lot::Mutex`); multiple independent processes
opening the same directory are rejected. Mechanism: `open()` acquires an
exclusive `flock` (via `fs4`) on a `.segment-buffer.lock` sidecar,
fail-fast with `SegmentError::Locked`; the handle lives in
`lock_file: Option<std::fs::File>` and is released on `Drop`. Loom tests
bypass the lock via `open_with_store` (`lock_file: None`; loom does not
model the filesystem). **If you refactor `open()` or `open_with_report()`,
lock acquisition MUST happen after `create_dir_all` and BEFORE any filename
parsing or state publication.**

## Delivery model and layer split

At-least-once delivery; **idempotency lives in the caller's server** (on
`(producer_id, seq)`). `append()` returns the item's stable `u64` seq;
`delete_acked(seq)` is the commit point. The library owns queue, seqs,
segment format, and crash recovery — NOT: cursor persistence (monitor365's
SQLite), cloud sync orchestration, HTTP/retry/auth, server-side dedup,
backpressure policy (metrics only: `store_pressure()` / `is_overloaded()`).
If a proposed feature pulls any of those in, reject it. See
`docs/DOMAIN_LANGUAGE.md` for the full layer table and the consistency
model (including the two documented, by-design `read_from` race windows
under concurrent `delete_acked`/`flush`).

## Durability model

`DurabilityPolicy`: `Maximal` (fsync file + dir) / `Segment` (file only) /
`Throughput` (**default since v0.6.0** — no fsync; the cloud is durable).
Threaded through `SegmentStore::write_atomic` as a third parameter. Full
table in `docs/DOMAIN_LANGUAGE.md`.

## Commands

CONTRIBUTING.md is canonical. The daily set (the `encryption` feature is
off by default — CI runs everything twice, once with
`--features encryption`):

```bash
cargo test --no-fail-fast --features encryption   # tests (both feature sets in CI)
cargo clippy --all-targets --features encryption -- -D warnings
cargo fmt --all -- --check
nix develop                                        # devShell (zstd, pkg-config, nextest, formatters)
nix fmt                                            # treefmt: nixfmt + rustfmt (edition 2021)
nix flake check                                    # build, test, clippy, fmt, doc under sandbox
scripts/verify-gate.sh                             # the 19-gate source of truth (see docs/VERIFICATION.md)
nix develop .#msrv -c cargo check --all-targets --features encryption
RUSTFLAGS="--cfg loom" cargo test --features loom --test loom --release
cargo run --release --example scaling -- 10000000  # NOT part of the gate; 15-45s
cargo +nightly fuzz run fuzz_corrupted_read -- -max_total_time=60   # see fuzz/README.md
```

## Feature flags

`default = []`; `encryption` (aes-gcm + chacha20poly1305 + rand; the
`SegmentCipher` trait is always available, only the built-in ciphers are
gated); `fuzz` (fuzz_hooks module, not semver-stable); `loom` (trait +
`open_with_store`, not semver-stable). **Known false positive:**
rust-analyzer reports `unresolved import segment_buffer::AesGcmCipher` in
`examples/encrypted.rs` because it does not enable the feature — real
builds compile cleanly.

## Architecture

Three layers: `src/segment.rs` (PURE format: envelope, filenames,
encode/decode, no I/O) → `src/store.rs` (the sealed `SegmentStore` trait +
`RealStore`; every filesystem call goes through it, invoked OUTSIDE the
mutex) → `src/lib.rs` (`SegmentBuffer`: mutex, flush policy, seq
invariants). The trait object costs ~5 ns/call; a type parameter was
rejected as ~20-callsite churn for testing-only gain. Crash recovery is
`ls` + parse filenames (`seg_{start:012}_{end:012}.zst`; `.tmp` deleted;
head/next seq rebuilt); there is no WAL and no metadata DB. Filename
contract: `segment::filename` + `segment::parse_filename` must stay in
sync and keep parsing monitor365-era files. The 8-byte `SBF1` envelope is
auto-detected (magic + zero reserved bytes; legacy v1 files read
transparently) — see `docs/DOMAIN_LANGUAGE.md` for the byte layout and
the 2⁻⁵⁶ false-positive rationale.

## Critical concurrency invariants

- **`start_seq`/`end_seq` and the returned seq MUST be computed inside the
  same mutex acquisition that takes `unflushed`.** This was a real race
  fixed post-extraction; do not split the lock.
- **The mutex is NEVER held across file I/O or across a `for_each_from`
  callback.** `flush()` drops it before `write_segment`; `for_each_from`
  snapshots the in-memory tail under the lock and releases it before the
  callback (panic-free re-entrancy since v0.5.5).
- The `delete_acked` clamp (`head_seq = min(new_head, next_seq -
  unflushed.len())`) is loom-proven across every two-thread schedule
  (`tests/loom.rs`).
- The scan-cache `mtime` is captured BEFORE `store.scan()` — any
  mid-scan rename leaves the cached mtime stale and forces a re-scan.
  Keep that ordering if you refactor `scan_segments`.
- `read_from` has two documented race windows (spurious NotFound under
  concurrent delete; transient gap under concurrent flush). They are
  by-design; making `read_bytes` swallow NotFound would mask real
  corruption. Tests: `src/tests.rs`, `src/property_tests.rs`, `tests/loom.rs`.

## Encryption

`AesGcmCipher`: `[12-byte nonce][ct + 16-byte tag]` — byte-compatible with
monitor365; do not change without a migration story. `XChaCha20Poly1305Cipher`
(24-byte nonce) is what `recommended_cipher(key)` installs for new buffers.
No envelope marker distinguishes the ciphers today (envelope v2 design doc
covers the migration path). `docs/CIPHERS.md` has the details and the
bring-your-own-AEAD trait contract.

## Code conventions

`#![warn(missing_docs)]` on; `# Errors` / `# Example` doc sections; tests
use `TempDir` + `test_config()` (`FlushPolicy::Batch(4)`; concurrency tests
use `Manual` — rule 7 in docs/VERIFICATION.md); the private field is
`unflushed: Vec<T>` (distinct from the public `pending_count()`); top-level
doc example is `#![no_run]`. Lint posture: `RUSTFLAGS=-D warnings` +
clippy `-D warnings` with `pedantic + nursery + restriction lints` denied
in Cargo.toml. Library code is clean under all of them (zero
unwrap/expect/indexing/panic paths); tests/benches/examples carry a
targeted `#![allow(...)]` block. Library code keeps the `Mutex<Compressor>`
invariant and uses `try_from`/`saturating_*` instead of `as`/unchecked math.

## CI / MSRV / gates

- Matrix: `ubuntu-latest` × `stable` + `1.87` (fleet cue policy `#CIWorkflow`
  allows only ubuntu runner lanes — the macOS leg was removed 2026-12-11;
  see ROADMAP.md "Open questions"). `permissions: contents: read`.
- **MSRV 1.87** (`rust-version` in Cargo.toml; bumped from 1.86 on 2026-12-11 for the RUSTSEC-2026-0385 `ctutils` fix). `scripts/check-msrv.sh`
  asserts Cargo.toml + ci.yml + flake.nix + docs/MSRV.md agree; the CI
  `msrv-consistency` job runs it. Dependency pins must keep the MSRV buildable
  (see the 2026-12-11 pin-back in CHANGELOG).
- **`Cargo.lock` is committed** (Nix reproducibility); `git add -f
  Cargo.lock` if dropped.
- Loom: run with `--release` (schedule enumeration is slow in debug);
  14 tests; the CI `loom` job enforces it.
- jscpd duplication gate (2% threshold, config-file invocation ONLY — CLI
  flags yield false 0; `.jscpd.json`; v3's `--exitCode` is broken, the jq
  check in scripts/check-duplication.sh is the enforcement).
- Nightly bench workflow (`bench-nightly.yml`) runs `cargo bench --features
  encryption` daily; regressions visible only in the Actions log.
- Supply chain: BOTH `cargo audit` AND `cargo deny check` (verify-gate +
  CI supply-chain job). `cargo supply-chain publishers` is an
  informational publisher-ownership sweep when reviewing Cargo.lock bumps.
- The dependency pins that keep MSRV: `aes 0.9.2` (0.9.3+ needs 1.89),
  `generator 0.8.11` (0.8.12+ needs 1.95, via loom), `proptest 1.11.0`
  (1.12+ needs 1.88); `ctutils` is UNPINNED at >= 0.4.9 since the MSRV
  moved to 1.87 for its security fix. `cargo update` re-breaks these —
  re-pin with `--precise` when it does.

## Scope discipline

- **No background flush worker** — decoupling is a caller-owned
  `FlushPolicy::Manual` + timer thread (`examples/background_flush.rs`);
  a library worker would add a hidden thread, worsen error propagation,
  and duplicate what callers already do. Design rationale:
  `docs/planning/2026-07-21_08-26_flush-worker-and-tier-0-levers.md`.
- **Backpressure is metrics, not policy** — `store_pressure()` /
  `is_overloaded()` only; the drop/sample/block decision is upstream
  (`examples/backpressure.rs`).
- **Cloud-sync extraction stays upstream** — a future extracted sync crate
  would consume this one, never merge with it; do not use "it will be
  extracted someday" to pull cursors/retry/HTTP into this crate.

## Releases

Full runbook: **[docs/RELEASE.md](docs/RELEASE.md)**. Quirks that bit us:
`gh release create` fails demanding the `workflow` scope — use
`gh api --method POST repos/LarsArtmann/segment-buffer/releases -f
tag_name=...`; never pass `target_commitish` pointing at a tag (404s);
draft GitHub release notes BEFORE pushing the tag; never two releases in a
day without a soak; CI green on the target branch (`gh run list --limit 4`)
before tagging — local-only green is not a release green.

## Docs health

Living docs drift every release; `scripts/verify-gate.sh` carries lychee,
html_root_url, and changelog-links gates. Re-run the docs-health pass after
any release that adds/renames/removes a public item, feature, or
dependency. `docs-gates run .` is the local corpus battery; the audit-all
backlog is ratchet-pinned in `.docs-gates.json` (never raise; drain down).
Historical `docs/{status,planning,perf}` are point-in-time snapshots —
annotate, never rewrite; fully-resolved reports move to `docs/status/archived/`
via `git mv` with a `> **Live remainder:**` banner after `check-rows` passes.

## Verification discipline

The 10 hard rules and the session-end checklist live in
**[docs/VERIFICATION.md](docs/VERIFICATION.md)** (never claim working-tree
state without a fresh `git status`; never invent baselines; line-number
citations banned; run the gate before "done"; supply-chain = audit + deny;
loom invocation; `Manual` for concurrency tests; cfg-gate encryption
doctests; CI green before tag; CI-red is stop-work).
