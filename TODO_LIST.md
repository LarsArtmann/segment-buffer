# TODO List

Short- and mid-term improvement tasks — actionable, bounded, with status.
This file tracks only work that is **not** blocked on a format change or a
missing concrete consumer. Long-term vision and raw ideas (async I/O,
envelope v2, second `SegmentStore` impl, streaming cipher, nightly benchmark
CI) live in [ROADMAP.md](ROADMAP.md); shipped work lives in
[CHANGELOG.md](CHANGELOG.md); current capabilities in
[FEATURES.md](FEATURES.md).

Settled design decisions (health-check primitive rejected, panic-free API
shipped, `mtime` gap formally accepted, `segment_count` type documented,
flush-worker rejected, DurabilityPolicy default flipped to `Throughput` in
v0.6.0, compression-level default changed to 1 in v0.5.7) are recorded in
[ROADMAP.md](ROADMAP.md) § Non-goals, [CHANGELOG.md](CHANGELOG.md), and
[AGENTS.md](AGENTS.md) — they do not belong here.

Status legend: `[ ]` pending · `[~]` in progress.

---

## Testing & code quality

- `[ ]` **Make `cargo update` MSRV-aware (`resolver = "3"`).** An empty
  `[workspace]` table with `resolver = "3"` in Cargo.toml makes dependency
  sweeps prefer versions compatible with `rust-version = "1.87"`, so a
  BuildFlow `cargo-update` run stops re-breaking the nix MSRV build (the
  2026-12-11 morning break needed manual `--precise` re-pins, and the same
  evening a full `buildflow --fix` re-run re-broke `aes`/`generator`/`proptest`
  live — nix's vendor check rejected them under rustc 1.87). Verify with a
  deliberate `cargo update` + `nix flake check` that the pins
  (`aes 0.9.2`, `generator 0.8.11`, `proptest 1.11.0`) survive.
  Source: the 2026-12-11 buildflow sweep (nix-build failure root cause).

- `[x]` **`Hash` for `FlushPolicy` + `DurabilityPolicy`.** Both are `Copy`
  enums with no interior data. Adding `#[derive(Hash, Eq)]` enables them as
  `HashMap` keys for callers that bucket by policy. Low-effort derive, no
  behavior change.
  Source: Pareto plan D9.

- `[ ]` **HashMap-key tests for `FlushPolicy` + `DurabilityPolicy`.** The
  `Hash + Eq` derives shipped in v0.6.0 but no test pins the contract; two
  unit tests asserting both policy enums work as `HashMap` keys close it.
  Source: debt-closeout report §f items 28-29.

- `[ ]` **Pin the jscpd version in CI.** `ci.yml` installs `jscpd@3` (the
  major floats); pin the exact version so a jscpd release cannot change
  gate behavior mid-week.
  Source: debt-closeout report §f item 12.

- `[ ]` **Tighten the jscpd threshold to 1.5%.** The intentional clones are
  now marked or extracted, so the 2% threshold has more headroom than the
  ~1% baseline needs.
  Source: debt-closeout report §f item 26.

---

## Benchmarks & performance

- `[x]` **Nightly benchmark CI workflow.** A scheduled GitHub Actions job
  (`.github/workflows/bench-nightly.yml`) that runs `cargo bench --features
  encryption` on master with criterion baseline caching between runs.
  Enables regression detection between releases without manual re-benching.
  Source: Pareto plan D5.

- `[ ]` **`cargo bench --no-run` compile gate in CI.** A PR step that builds
  all 16 bench targets without running them, so a bench that stops
  compiling cannot rot for weeks unnoticed.
  Source: debt-closeout report §f item 18.

---

## CI / process

- `[x]` **jscpd duplication gate in CI.** A `jscpd` step in CI that fails
  on code duplication above 2% (current baseline: ~1%). Configured via
  `.jscpd.json`, wired into both `ci.yml` and `scripts/verify-gate.sh`.
  Source: Pareto plan D6.

- `[ ]` **Prepare the next release (v0.6.1).** Run the AGENTS.md release
  runbook: CI green on the target branch, verify-gate 19/19, version bump
  (`Cargo.toml` + `html_root_url`), CHANGELOG section, tag, crates.io
  publish, GitHub release.
  Source: debt-closeout report §f item 36.

- `[ ]` **Slim AGENTS.md to the 220-line budget.** Move the release runbook
  and verification-discipline detail into `docs/RELEASE.md` /
  `docs/VERIFICATION.md`, running `docs-gates freshness . --pre-flight` and
  the `--margins` report around the rewrite so historical items keep their
  token quorum.
  Source: buildflow preflight warn (391 lines vs 220 max).

- `[ ]` **(repo: BuildFlow) Document the `BUILDFLOW_NO_RESULT_CACHE=1`
  stale-result bypass.** Result-cache keys cover matched files only, so a
  finding can replay after its cause was deleted; the bypass and its
  tradeoffs belong in the BuildFlow docs, not per-repo workarounds.
  Source: buildflow failure-triage reference, hit during the 2026-12-11 sweep.

---

## See also

- [ROADMAP.md](ROADMAP.md) — long-term direction: async I/O, envelope v2
  (streaming CBOR early-stop, Blake3 checksum, compression negotiation,
  metadata block, cipher auto-detection), streaming cipher, second
  `SegmentStore` impl.
- [CHANGELOG.md](CHANGELOG.md) — shipped work.
- [FEATURES.md](FEATURES.md) — current capability inventory by status.
- [`docs/planning/2026-07-20_05-50_envelope-v2-design-and-v0.6-deferrals.md`](docs/planning/2026-07-20_05-50_envelope-v2-design-and-v0.6-deferrals.md)
  — full rationale for the envelope v2 deferrals.
- [`docs/planning/2026-07-21_08-26_flush-worker-and-tier-0-levers.md`](docs/planning/2026-07-21_08-26_flush-worker-and-tier-0-levers.md)
  — Pareto plan and addendum covering the perf batch that shipped
  (tuning guide, Vec recycling, background-flush pattern example).
- [`docs/planning/2026-08-11_05-12_post-v0-6-0-pareto-code-quality-ci-hardening.md`](docs/planning/2026-08-11_05-12_post-v0-6-0-pareto-code-quality-ci-hardening.md)
  — the post-v0.6.0 Pareto plan (executed 2026-08-11, all phases P0–P6 complete).
