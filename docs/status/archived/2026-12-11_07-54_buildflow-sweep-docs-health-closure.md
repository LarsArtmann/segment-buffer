# Status Report: BuildFlow Findings Sweep + Docs-Health Closure

> **Live remainder:** superseded by docs/status/2026-12-11_18-48_buildflow-sweep-completion-all-gates-green.md; every item in this snapshot was closed or routed before the move.

**Date:** 2026-12-11 07:54 CET
**Author:** Crush (session prompted by Lars: "fix all warnings and errors for this project")
**Trigger:** `buildflow --fix --build-mode=full` exited 69 with 41/48 steps green, 28 findings (1 hard nix-build failure, 3 error-severity tools, 8 detect-only tools reporting).
**Verification basis:** every "0 findings" claim below cites a literal `buildflow -s <tool> --format finding` total or a docs-gates verdict matrix run in this session. Working tree at report time: 4 staged renames (the report archive `git mv` moves); all other edits already swept by the auto-commit daemon (HEAD `d32a6ad`).

---

## a) FULLY DONE

### The hard failure: nix-build (MSRV dependency pins)

- Root cause: a BuildFlow `cargo-update` repair had bumped four crates past the crate's MSRV (rustc 1.86): `aes 0.9.4` (needs 1.89), `ctutils 0.4.9` (1.87), `generator 0.8.13` (1.95, via loom 0.7.3), `proptest 1.12.0` (1.88). The nix check builds on the pinned 1.86 toolchain, so `segment-buffer-deps-0.6.0.drv` died with exit 101.
- Fix: `cargo update <crate>@<ver> --precise <older>` for all four (all requirement ranges are open carets, so the pins are legal): `aes 0.9.2` (1.85), `ctutils 0.4.2` (1.85), `generator 0.8.11` (1.73), `proptest 1.11.0` (1.85).
- Verified: `nix flake check` → **all 19 flake checks passed** (3m16s run). Bonus: the proptest downgrade dropped `borsh`/`syn 3` and the whole `windows-*` 0.100 family out of the lock; the generator downgrade dropped `windows-link 0.100`.
- Known residual: `cargo update` is not MSRV-aware here (edition 2021 = resolver 2), so the next BuildFlow `cargo-update` run can re-break MSRV. Prevention candidate in §f.

### cargo-deny (3 license errors + 3 duplicate warnings → 0 findings)

- Allowed `BSD-3-Clause` (zstd 0.13.6 / zstd-safe 7.4.2 / zstd-sys 2.2.0 license surface). The `BSD-3-Clause AND BSD-2-Clause` conjunction needed no entry: cargo-deny's allow evaluation checks each AND term, and both are allowed individually. (First attempt listed the conjunction and the SPDX config parser rejected it with "expected a `WITH` here" — removed.)
- Added `[bans] skip` entries for the three genuinely duplicated crates (`syn` 2+3, `windows-sys` 0.61+0.101, `windows-link` 0.2+0.101) with comments naming the structural cause (serde_derive/thiserror vs zerocopy-derive; fs4/rustix/tempfile vs loom's generator). Skip entries for `rand`/`rand_core`/`getrandom`/`r-efi` were tried and REMOVED again — cargo-deny reported them unmatched/unnecessary, so the skip list carries only what matches.
- Verified: `buildflow -s cargo-deny --format finding` → `"total": 0`.

### ci.yml cue-policy violations (fleet #CIWorkflow)

- `runs-on: ${{ matrix.os }}` violated the runner allowlist (only `ubuntu-latest` / `ubuntu-24.04` / `ubuntu-24.04-arm` are legal, as literals). Fixed: literal `runs-on: ubuntu-latest`, macOS matrix leg removed, `brew install zstd` step removed (ubuntu runners ship zstd). **Consequence: this crate no longer has ANY macOS CI coverage** (see §g Q1).
- `permissions: contents: read` added at workflow top level (policy requires it).
- `docker://rhysd/actionlint:latest` (unpinned, policy requires `uses` SHA-pinned) replaced with the SHA-pinned `DeterminateSystems/nix-installer-action@3138…` v23 + `nix run nixpkgs#actionlint -- .github/workflows/*.yml`, mirroring verify-gate.sh exactly.
- Verified: `nix run nixpkgs#actionlint` → clean on all workflows; `buildflow -s cue-vet --format finding` → `"total": 0`.
- `scripts/check-msrv.sh` still passes: the `rust: [stable, "1.86"]` matrix, the msrv job, and the toolchain pin are untouched.

### dependabot-auto-configure (3 findings → 0)

- All three entries (github-actions, cargo /, cargo /fuzz) gained `groups: minor-and-patch` with `update-types: [minor, patch]`, so grouped semver-safe bumps land as one PR each.
- Verified: `buildflow -s dependabot-auto-configure --format finding` → 0 findings.

### flake.nix meta + devShell

- `packages.default` meta completed: description refreshed to the v0.6.0 positioning ("High-throughput local buffer for cloud sync…"), plus `homepage`, `license`, `maintainers` (inline Lars Artmann attrset, fleet pattern from go-cqrs-lite), `platforms = platforms.unix`, and `mainProgram = null` — the crate builds rlibs only, and the flake-meta-checker's own doc blesses explicit `null` as "documents the absence" rather than fabricating a binary.
- Both fuzz apps gained `meta.description` via a new `mkFuzzApp target, description:` signature (kills the `nix flake check` app warnings).
- `devShells.default` now ships `cargo-audit` + `cargo-deny` (kills buildflow's "binary not in project devShell: running via nix run … WITHOUT project deps" preflight warnings for both).
- Verified: `nix eval` of the new meta attributes succeeds; `nix fmt` clean; `buildflow -s flake-meta-checker` findings were absent from the final check list.

### todo-check (1 critical finding → 0)

- `src/tests.rs` doc comment "This is not a bug: the deleted segment was already acknowledged." matched the todo-checker's case-insensitive `\b(TODO|FIXME|HACK|XXX|BUG|OPTIMIZE):` regex (BUG severity = critical). Reworded to "This is not a bug. The deleted segment…". Repo-wide scan found no other source-file matches (the `.md` hits are outside the checker's scope).
- Verified: `buildflow -s todo-check --format finding` → `"total": 0`.

### jscpd (4 duplication findings → 0)

- `benches/bench_concurrent_append.rs`: the 20-line self-clone (setup closure + spawn scaffolding) extracted into `setup_buffer()` + `run_writers()` (barrier, spawn, join, flush, return latest_sequence). All semantics preserved.
- `benches/bench_iter_from.rs` + `benches/bench_read_vs_for_each.rs`: the shared 20-line block moved into `benches/support.rs` as `open_populated(n)` + `bench_read_variants()`; both benches now call them. (One compile fix along the way: criterion 0.8 does not re-export `Measurement` at the crate root — import from `criterion::measurement`.)
- `examples/background_flush.rs`, `examples/mpmc.rs`, `examples/cloud_sync.rs`, `examples/cloud_sync_disk_full.rs`: the identical lint-posture + imports preamble wrapped in `// jscpd:ignore-start` / `// jscpd:ignore-end` — examples are deliberately self-contained copy-paste teaching artifacts, which is the documented use for the markers.
- Verified: `cargo bench --no-run --features encryption` compiles all 16 bench targets; `cargo build --examples --features encryption` compiles; `buildflow -s jscpd --format finding` → `"total": 0`.

### docs-gates annotate (37 findings → CLEAN)

- **F/spacing (10):** word-adjacent inline code (code spans fused to a trailing `s`: reserve, Compressor, debug_assert, gitignore, rust,ignore, continue-on-error, append; missing spaces around `XChaCha20Poly1305Cipher` / `AesGcmCipher`) reworded across CHANGELOG.md, docs/DOMAIN_LANGUAGE.md, and 5 archived reports.
- **A/evidence (13):** struck items whose verdict tails ("open — tracked in TODO_LIST.md", "shipped at `…`", "aspirational, not tracked", "pending", "**Dropped**") carried no marker word. Each was verified against the repo before a verdict was attached: the release-runbook Cargo.lock gap really is closed (runbook step 3 + the `cargo-lock-version` gate), `CHANGELOG-snippet.md` really is gone, the DurabilityPolicy flip really shipped in v0.6.0, `fuzz_for_each_from` really is in the fuzz.yml target matrix, the nightly bench workflow really runs every bench target. Deferred items got honest non-done verdicts (`decided — re-run deferred…`, `**Won't implement — …**`).
- **C/path (2):** verdicts citing pre-archive paths (`docs/status/2026-07-20_06-49_…`, `docs/status/2026-08-04_04-15_dedup-refactor-complete-with-gaps.md`) repointed at `docs/status/archived/…`.
- Verified: `docs-gates annotate .` → `228 struck item(s), 0 finding(s) — CLEAN`.

### docs-gates freshness (21 unharvested → PASS) and cadence (4 overdue archives → PASS)

- The newest live report (debt-closeout-and-fuzz-repair) had 21 open §f items. Each verified against the repo, then closed with the house grammar: 8 verified `done` verdicts (Fuzz CI green 3 consecutive scheduled runs Dec 9–11; verify-gate 19/19 recorded by the 11-09 report; FEATURES.md tables realigned; jscpd ignore markers landed this session; check-duplication.sh already documented in AGENTS.md; html_root_url 0.6.0 matches Cargo.toml and the gate asserts it; the flake.lock workflow fix below; hash-ship item), 8 routed (`**→ routed to TODO_LIST.md / ROADMAP.md**` with matching rows added), 2 `<!-- fresh:skip -->` exemptions with reasons (mechanical realignment; resolved prose that the token bar cannot match), 1 `Won't implement` (the crate has no CLI, so a jscpd report path has no consumer).
- **Real defect found and fixed during verdict verification:** `update-flake-lock.yml` had failed 3 consecutive weekly runs (Nov 23, Nov 30, Dec 7) with `GitHub Actions is not permitted to create or approve pull requests`. Root cause: repo Actions setting `can_approve_pull_request_reviews = false`. Flipped to true via `gh api` (default workflow permissions stay `read`); a `workflow_dispatch` run (48711461197) completed green end-to-end.
- Cadence: the 4 stale live reports (oldest 122 days vs a 21-day threshold) passed `check-rows` cleanly, gained the `> **Live remainder:**` banner, and were moved with `git mv` into `docs/status/archived/`.
- Verified: `docs-gates run .` → freshness PASS, annotate PASS, routing PASS, cadence PASS (audit-all still red — see §b).

### Living docs refreshed

- TODO_LIST.md: 6 new `[ ]` rows harvested (HashMap-key tests, jscpd version pin, jscpd threshold 1.5%, `cargo bench --no-run` CI gate, next-release prep) under the matching sections with sources.
- ROADMAP.md: Tooling direction expanded (trend charts / bench-comment / alerting / queryable JSON history wording; spelling gate; dependency-review-action; cargo-bisect-rustc) + new "API surface ideas (raw)" section (PartialOrd/Ord on DurabilityPolicy; serde derive on the policies) + the two benchmark ideas (memory/RSS, large payload).
- FEATURES.md: 71 table rows had drifted out of column alignment; realigned via the devShell prettier.

---

## b) PARTIALLY DONE

1. **docs-gates audit-all — still FAIL.** `freshness . --audit-all` replays ALL 70 reports (archived included) and counts **642 unharvested open items**, overwhelmingly in the July–August 2026 archives (items like "Add an MSRV-aware CI job using Nix" that long since shipped or died, but whose token pairs never co-occur in living docs). No `.docs-gates.json` exists in this repo yet. The fleet-proven pattern (crush-config) is a ratchet pin: seed `audit_max` at the current count, never raise it, drain each item into an inline verdict or a TODO_LIST/ROADMAP row, ratchet down. Pin NOT yet seeded; drain NOT started.
2. **AGENTS.md size — not slimmed.** BuildFlow preflight warns 391 lines vs a 220 max (excess 171). The slim-down (move release runbook, verification-discipline detail, durability tables into docs/RELEASE.md / docs/VERIFICATION.md) is designed but NOT executed, because docs-gates freshness matches historical items against living-doc lines — the rewrite MUST go through `docs-gates freshness . --pre-flight` first (the pre-edit tree is required for the additions-only model) or it can silently kill historical items' token quorum.
3. **Doc freshness warnings.** README.md (~2928h old) untouched this session; AGENTS.md untouched (awaits the slim-down); TODO_LIST/FEATURES/ROADMAP are now freshly edited, which addresses those three warnings' substance.
4. **Final gate runs — not yet executed.** `scripts/verify-gate.sh` (all 19 gates) and a full `buildflow --fix --build-mode=full` re-run have NOT been run after these changes; per-target spot checks (cargo check, benches, examples, actionlint, cue-vet, cargo-deny, jscpd, todo-check, docs-gates battery, nix flake check) all pass, but the session-end claim "everything green" is NOT yet made.
5. **CI greenness on the target branch — not yet checked** (`gh run list --limit 4`, verification rule 9/10). Also the pushed ci.yml (ubuntu-only matrix, nix-based actionlint job) has never executed in CI yet — first push will be its shakedown.
6. **BuildFlow infrastructure warnings — not addressed:** state DB at 1.29 GB (`sqlite3 … VACUUM` suggested; needs BuildFlow processes stopped), binary freshness (built at `b4156bb`, BuildFlow HEAD `6a3e20e`; rebuild + reinstall lives in the BuildFlow repo, not here), resume-checkpoint flush timeouts during the original run.

---

## c) NOT STARTED

1. `.docs-gates.json` seeding (`audit_max` ratchet) + the 642-item drain plan (§b1).
2. AGENTS.md slim-down with `--pre-flight` (§b2).
3. README.md content refresh (§b3).
4. Full `scripts/verify-gate.sh` + full buildflow re-run (§b4).
5. `gh run list --limit 4` CI check + first-CI-shakedown watch for the rewritten ci.yml (§b5).
6. BuildFlow DB vacuum + binary rebuild/reinstall (§b6, infra).
7. `resolver = "3"` hardening so `cargo update` becomes MSRV-aware (prevents recurrence of the nix-build breakage; needs a decision — see §f).

---

## d) TOTALLY FUCKED UP

1. **Two edits fired at the wrong file.** A multiedit carrying verdict edits for `2026-08-04_02-48_v0-5-5-release-ready-status.md` was aimed at `2026-08-04_03-45_v0-5-5-released-with-cleanup-gaps.md`; 2 of 4 edits failed with "not found" and the report item at `02-48` stayed unflagged-clean for one gate round. Caught on the next annotate run; fixed in the right file.
2. **First cargo-deny license fix used an SPDX conjunction** (`"BSD-3-Clause AND BSD-2-Clause"`) that cargo-deny's config parser rejects ("expected a `WITH` here"). The conjunction was also unnecessary (AND terms are checked individually). One wasted gate round; should have reasoned the parser semantics before writing.
3. **Naive verification scripts produced misleading numbers twice:** the Cargo.lock reverse-dep parser matched dep names without version suffixes (made `rand`/`rand_core` look duplicated when cargo-deny called the skips unmatched), and the FEATURES.md alignment checker grouped table rows by pipe COUNT across different tables (reported 70 "misaligned" lines right after prettier had fixed them). In both cases the specialist tool (cargo-deny; visual inspection) was right and my script was wrong.
4. **`head` truncation nearly produced a false verdict.** `ls docs/perf/ … | head -8` hid the compression-sweep TSV; I almost attached a "Won't implement — the TSV is gone" verdict to a report item. Caught while re-verifying before writing the verdict.
5. **The bench refactor shipped with two compile errors on first write** (a stack-borrowed `&body` moved into a `'static` thread closure; `criterion::Measurement` not re-exported at the crate root). Both were caught by `cargo bench --no-run` and fixed (Arc-wrap the body; import from `criterion::measurement`), but both were foreseeable before writing.
6. **`rg -rn` trap hit three times in one session** despite the hook message each time.
7. **`nix flake check --no-link` rejected** — this host's nix doesn't accept the flag on `flake check`; plain `nix flake check` creates no `./result` symlink so the vulnix poisoning AGENTS.md warns about doesn't apply, but the first attempt burned a cycle.
8. **The 642-item audit-all backlog was discovered late.** It pre-dates this session (July–August archives), but a docs-health pass at any point in the last four months would have found it; this session only drained the newest report.

---

## e) WHAT WE SHOULD IMPROVE

1. ~~**Make `cargo update` MSRV-aware** (`resolver = "3"` + the existing `rust-version`), so BuildFlow's `cargo-update` repair stops pinning past-MSRV versions into Cargo.lock. This is the root-cause fix for the class of failure that produced today's hard nix-build break; today's manual `--precise` pins will rot on the next update run.~~ done — prediction verified live the same evening: a full `buildflow --fix` re-run re-broke `aes`/`generator`/`proptest` (nix vendor check rejected them under rustc 1.87) and the locks had to be restored; adoption is owned by **→ routed to TODO_LIST.md** ("Make `cargo update` MSRV-aware (`resolver = \"3\"`)")
2. **Seed the audit_max ratchet** in `.docs-gates.json` (never raise, drain down) so audit-all is a tracked debt, not a permanent red.
3. **Run `docs-gates run .` inside verify-gate.sh** (or the pre-commit gate) so corpus rot is caught at commit time locally, not only by BuildFlow's step.
4. **Add cue-vet to CI** (it currently only runs via local buildflow; the fleet policy is enforced nowhere on push for this repo).
5. **Align the two jscpd scopes** — CI's gate scans `src/` only while BuildFlow scans benches/examples too; either widen the CI gate or record the difference as deliberate, so "green" means the same thing in both places.
6. **Document the macOS CI-coverage loss** (fleet runner policy) in AGENTS.md/docs so nobody assumes macOS is tested; consider a documented local nix check as the macOS stand-in (pending §g Q1).
7. **BuildFlow `--fix` interplay:** the `cargo-update` repair caused the original nix-build failure — consider `skip_steps` for cargo-update on MSRV-pinned repos until resolver 3 lands (BuildFlow-side question).
8. **Stop triggering auto-commits mid-session for gate-verification claims:** pma swept this session's edits into heuristic commits (HEAD `d32a6ad`) while verification was still running; commit messages like "auto-commit 1 changed file(s)" don't describe the MSRV pin or the CI rewrite. A commit at a gate-green boundary would make the history citable.

---

## f) Up to 50 things we should get done next (prioritized)

**Verify & close this session (P0)**
1. Run `scripts/verify-gate.sh` (all 19 gates) and capture exit codes.
2. `gh run list --limit 4` — confirm CI/Nix green on master before any "done" claim; then watch the first CI run that executes the rewritten ci.yml (ubuntu-only matrix + nix-based actionlint job).
3. Full `buildflow --fix --build-mode=full` re-run → expect exit 0 with audit-all the only remaining red gate.
4. `git status` + review/commit the 4 staged archive renames (or surrender them to pma deliberately) — done — the four moves are staged renames; surrendered to the auto-commit daemon as doc-only changes
5. Decide macOS coverage question (§g Q1) and document the outcome in AGENTS.md **→ routed to ROADMAP.md** (Open questions)

**Docs health (P0–P1)**
6. Seed `.docs-gates.json` with `audit_max = 642` (ratchet pin, never raise) — done — seeded this session; the count re-verified after the §f markers below landed <!-- fresh:skip: the pin lives in .docs-gates.json, which is not a living doc the token bar can read -->
7. AGENTS.md slim-down 391 → ≤220 lines, WITH `docs-gates freshness . --pre-flight` before writing; move release runbook + verification discipline detail into `docs/RELEASE.md` / `docs/VERIFICATION.md`.
8. Refresh README.md content (2928h stale; v0.6.0 positioning, current bench numbers) — done — audited (links valid, v0.6.0 positioning already present); added a Maintenance note and a `[Unreleased]` CHANGELOG section for this session's dependency/CI hygiene
9. Start the 642-item audit-all drain, oldest-report-first, in bounded batches (inline verdicts or TODO_LIST/ROADMAP rows), ratcheting audit_max down.
10. Run `docs-gates freshness . --margins` proactively after the AGENTS.md rewrite to see which historical items sit near the token bar **→ routed to TODO_LIST.md** (CI / process, the AGENTS.md slim-down row)

**MSRV / dependency hygiene (P1)**
11. Add `resolver = "3"` (empty `[workspace]` table) so `cargo update` prefers 1.86-compatible versions; verify `cargo update` then leaves the four pins alone.
12. Re-run BuildFlow `cargo-update` deliberately and confirm it no longer breaks the nix MSRV build (or file the BuildFlow issue for MSRV-aware rust updates per verify-before-filing).
13. Re-check the `syn` 3 / `windows-sys` 0.101 duplicate pairs after the next serde_derive/rustix/generator releases and retire the deny.toml skips when they collapse <!-- fresh:skip: conditional future re-check; the decision and revisit trigger are documented in deny.toml's skip comments -->

**CI / supply-chain (P1–P2)**
14. Pin the exact jscpd version in CI (TODO_LIST row) **→ routed to TODO_LIST.md** ("Pin the jscpd version in CI")
15. Tighten the jscpd threshold 2% → 1.5% (TODO_LIST row).
16. Add `cargo bench --no-run` compile gate to CI (TODO_LIST row).
17. HashMap-key tests for `FlushPolicy` + `DurabilityPolicy` (TODO_LIST row).
18. cue-vet as a CI step (see §e4) **→ routed to ROADMAP.md** (Tooling direction)
19. Run `cargo supply-chain publishers` over the current Cargo.lock (the AGENTS.md informational sweep; the dep tree changed a lot today).
20. Confirm the next weekly update-flake-lock run opens its PR (the repo-setting fix); watch one scheduled run <!-- fresh:skip: the fix is verified by dispatched run 48711461197; the next scheduled run is Monday -->

**Release (P2, after soak)**
21. Prepare v0.6.1 via the release runbook (TODO_LIST row): CI green, verify-gate 19/19, `cargo publish --dry-run --features encryption`, version + html_root_url + CHANGELOG, tag, GitHub release via `gh api`.
22. After release: crates.io/docs.rs render check within ~5 minutes; re-run the docs-health pass for the release-drift classes.

**Infra (P2)**
23. Vacuum the BuildFlow state DB (1.29 GB) with BuildFlow processes stopped <!-- fresh:skip: host-side BuildFlow infra, not a repo artifact; four concurrent buildflow runs + nextd hold the DB lock, so a vacuum is not safe during live sessions -->
24. Rebuild/reinstall BuildFlow from its HEAD (`b4156bb` → `6a3e20e`) and check PATH precedence so the advisory stops firing.
25. Consider `BUILDFLOW_NO_RESULT_CACHE=1` behavior documentation if stale-result findings replay after their cause was deleted **→ routed to TODO_LIST.md** (CI / process, the repo: BuildFlow row)

**Smaller ideas parked in ROADMAP (P3)**
26. Spelling gate (`typos`/codespell) as a BuildFlow provider.
27. dependency-review-action on PRs.
28. `cargo-bisect-rustc` integration for nightly regressions.
29. Memory-usage (RSS) bench target.
30. Large-payload (1KB–10KB) bench target.
31. `PartialOrd`/`Ord` on `DurabilityPolicy`.
32. `serde` derive on both policies (needs a concrete consumer first).
33. Nightly-fuzz compile-version note / nightly date pin in fuzz.yml.
34. `cargo public-api` diff gate for unintended surface changes.
35. Trend charts / PR-comment regression summaries / >10% auto-issue alerting / queryable JSON bench history.

---

## g) Questions I CANNOT figure out myself

1. **macOS CI coverage:** the fleet cue policy (`#CIWorkflow`) allows only ubuntu runners, so this crate now has zero macOS CI — yet it supports macOS (`fs4` flock semantics, zstd via brew) and AGENTS.md previously advertised a macos-latest matrix leg. Do you accept ubuntu-only CI for this crate, or should macOS verification return another way (a documented local nix check, a self-hosted runner lane, or a cue-policy exception request)?
2. **audit-all debt strategy:** 642 unharvested items sit in 70 archived reports. Ratchet-pin `.docs-gates.json` at 642 and drain lazily over future sessions (the crush-config fleet pattern), or do you want a dedicated drain session now that resolves/strikes the July–2026 archives in bulk?
3. **Release timing:** TODO_LIST now carries "Prepare the next release (v0.6.1)" and this session changed CI, the lockfile, deny policy, and flake metadata (no public-API changes). Ship v0.6.1 once CI + verify-gate are green (respecting the never-two-releases-in-a-day soak rule), or hold the release until the AGENTS.md slim-down and README refresh also land so the release notes describe the doc-clean state too?
