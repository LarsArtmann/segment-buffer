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

- `[ ]` **Prepare the next release (v0.7.0 — minor, not v0.6.1).** The
  `[Unreleased]` set carries an MSRV bump (1.86 → 1.87, RUSTSEC-2026-0385)
  plus additive public API (`Hash` derives); the runbook semver table rules
  an MSRV bump a minor (precedent: 1.85 → 1.86 shipped in v0.5.0). State
  2026-12-12: verify-gate 19/19 and the docs-gates battery all green, CI +
  Nix + Fuzz + nightly bench green on origin/master, `cargo publish
  --dry-run` passes. Remaining: push the unpushed local commits, CI green
  on the tip, version bump (`Cargo.toml` + `Cargo.lock` + `html_root_url`
  + README Status), CHANGELOG section date, release notes drafted BEFORE
  the tag, tag, crates.io publish, GitHub release (gh api form per
  AGENTS.md).
  Source: debt-closeout report §f item 36; release review 2026-12-12.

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

- `[ ]` **Gate clippy on the pinned MSRV toolchain.** The
  `unchecked_time_subtraction` listing sat in both manifests for months
  because no gate runs clippy on the pinned toolchain: cargo treats unknown
  lint names in `[lints.clippy]` as manifest-level warnings (37 lines per
  build, E0602) that stable-toolchain gates cannot see, and enforces nothing.
  Add a verify-gate gate + CI step running `nix develop .#msrv -c cargo
  clippy --all-targets --features encryption -- -D warnings` and assert
  zero warnings, not just exit 0.
  Source: the 2026-12-12 lint-landmine removal (status report §a).

- `[ ]` **Triage the open dependabot PRs.** PR-32 (zstd 0.13→0.14 major,
  compiles + full CI green on the branch, blocked only by the stale root
  `Cargo.lock` its diff omits) and PR-30 (parking_lot 0.12→0.13 major, same
  shape) need an owner merge/close decision; the pin-conflicting minor PRs
  (proptest 1.12, rand, thiserror, aes-gcm) need closing or conflict-rebase
  outcomes. Majors change dependency behavior; the refresh is
  `cargo update -p <crate>` on the branch.
  Source: the 2026-12-12 publish-dry-run investigation (status report §a).

- `[ ]` **Run the publisher-ownership sweep once approved.** Blocked on
  yolo-mode approval of
  `cargo install cargo-supply-chain --locked`; the lockfile changed again
  on 2026-12-12 (lint-table removal re-validated it), so the
  AGENTS.md-mandated sweep after lockfile changes is due once unblocked.
  Source: 2026-12-11/12 verification sessions.

- `[ ]` **Drain the audit-all backlog oldest-first in bounded batches.**
  Pool 614 after the 2026-12-12 late-evening batch (was 656 under the current
  matcher; the 681 figure came from the stale deployed docs-gates 36c8a7c).
  The batch annotated all 40 open items in the five 2026-07-19 reports with
  inline verified verdicts, putting the pool back under the 631 pin and the
  whole battery green. Keep draining oldest-first until the pool sits at the
  honest baseline; never raise the pin.
  Source: docs-gates audit-all, 2026-12-12.

- `[ ]` **Refresh the deployed docs-gates binary (flake update + rebuild).**
  The system PATH docs-gates is 36c8a7c; GitHub main is 8357a8f, which
  carries the exact-route matcher fix (route_resolve.go). Post-drain
  (2026-12-13) even the stale binary reads green on this repo (audit-all
  605 ≤ 631, freshness FRESH), so this is no longer a greenness blocker —
  it is a correctness gap: the stale matcher still judges routes by token
  quorum (its pool count diverges, 605 vs 614) and future reports'
  exact-route arrows will false-red under it. SystemNix's flake.lock pins
  docs-gates nodes at older revs, so this needs `nix flake update
  docs-gates` in SystemNix plus a system rebuild.
  Source: the 2026-12-12 audit-all drain session (scratch-test
  reproduction isolated the stale binary; post-drain re-measure corrected
  the urgency).

- `[ ]` **Re-lock flake inputs deliberately.** `flake.lock` re-locked itself
  (nixpkgs + rust-overlay input bumps landed as an unpushed daemon commit on
  2026-12-12, author unknown). Floating branch inputs re-lock silently on any
  nix invocation; pin them to stable refs or make re-locks deliberate,
  reviewed events.
  Source: the 2026-12-12 foreign flake.lock commit observation.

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
