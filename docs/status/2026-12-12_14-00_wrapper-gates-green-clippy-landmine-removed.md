# Status Report: Continuation — Wrapper Gates Green, Clippy Landmine Removed

**Date:** 2026-12-12 14:00:35 (owner-provided clock, UTC-07:00; the machine's CET clock read 2026-12-12 17:35 +0100 at write time)
**Author:** Crush (session continuation of "fix all warnings and errors for this project", owner-directed full status update)
**Supersedes:** `docs/status/archived/2026-12-11_18-48_buildflow-sweep-completion-all-gates-green.md` (archived in this pass; its claims were true at final update and this report carries the same arc to closure).
**Verification basis:** every green claim below cites a literal tool run from this session. Current state at write time: origin/master `adfc770` with **CI + Nix success** (runs 48933057121 / 48933057174), local master a few commits ahead (the evening TODO_LIST/CHANGELOG/docs-gates sweeps; the foreign `flake.lock` re-lock `c1203c3` evaluated clean via `nix flake check`), `scripts/verify-gate.sh` 19/19 ALL GATES GREEN on the post-edit tree (6m42s), docs-gates battery 9/10 PASS with **audit-all honestly RED** (pool 681 vs pin 631 after the DF-threshold shift, §a7/§g1 — not new debt, pin never raised), working tree clean except this report and the staged 18-48 archive move.

---

## a) FULLY DONE

1. **The dependabot PR-32 "Publish to crates.io" failure is fully explained and the workflow hardened.** The failing `cargo publish --dry-run` (run 48891309509) died with cargo's "1 files in the working directory contain changes ... Cargo.lock" exit 101 after cargo itself re-resolved the lock ("Updating zstd v0.13.6 -> v0.14.5"). Root cause: dependabot PRs titled "in /fuzz" modify the **root manifest** (fuzz resolves zstd through the path dependency) without refreshing the workspace `Cargo.lock`, so the merge tree has a stale lock and cargo correctly refuses to package a dirty tree. The trigger (`paths: ["Cargo.toml"]`) is NOT misconfigured: PR-32 genuinely changes the root manifest; the earlier basename-matching hypothesis was wrong and is retired. The "crate segment-buffer@0.6.0 already exists" warning is the normal post-release state (v0.6.0 published 2026-08-10, matching tag + CHANGELOG; the tag-push publish job has an idempotency guard). PR-32's own CI run is green (48890955730), so the major zstd bump (0.13→0.14, zstd-safe 7→8, zstd-sys C 1.5.7→1.6.0) compiles and passes the full suite; only the lock refresh is missing. Fix applied: a pre-flight `cargo metadata --locked` step in publish.yml fails fast with an actionable `::error::` naming the exact fix; actionlint PASS. Merging stays an owner decision.
2. **`scripts/verify-gate.sh` executed twice as complete units — 19 passed, 0 failed, ALL GATES GREEN both times** (8m28s before the manifest change, 6m42s after it, so the "done" claim rests on post-edit state). Coverage: both clippy variants, both test feature-modes, doc, html_root_url, both cargo-lock gates, msrv-consistency, cargo-deny + cargo-audit, loom, lychee, changelog-links, actionlint, jscpd (1.04% vs 2% threshold), `nix flake check` all-checks-passed.
3. **Full `buildflow --fix --build-mode=full` executed** (6m27s): exactly one failing step, `nix-build`, and the failure is buildflow's own doing — its `cargo-update` step re-broke the three MSRV pins (aes 0.9.2→0.9.4, generator 0.8.11→0.8.13, proptest 1.11.0→1.12.0) and nix's vendor check rejected them under rustc 1.87, printing the exact `--precise` remediation. The §e1 "time bomb" prediction from the 18-48 report was verified live the same evening. The mutated `Cargo.lock` + `flake.lock` were restored to HEAD bytes (guarded restore, intent declared) before the daemon could sweep them; `cargo metadata --locked` re-verified in sync. All 28 original findings from the morning's exit-69 run remain resolved.
4. **The `unchecked_time_subtraction` landmine found and removed.** Chasing the audit-all regression after the TODO_LIST MSRV row was corrected (1.86→1.87), the gate's own token-coincidence diagnostic exposed the 2026-08-04 E0602 fix as undone (the daemon revert that report's §d documented): the explicit listing was still in BOTH manifests. Empirical proof on the pinned toolchain: `nix develop .#msrv -c cargo clippy --all-targets --features encryption -- -D warnings` emitted 37 warning lines (unknown-lint E0602 explanation) yet exited 0 — cargo treats unknown `[lints.clippy]` names as manifest-level warnings, so on 1.87 the lint was silently unenforced while stable runs hid the problem. Removed from `Cargo.toml` + `fuzz/Cargo.toml`; after removal the pinned-1.87 clippy is exit 0 with ZERO warnings and the stable default/encryption/fuzz variants all exit 0. CONTRIBUTING.md's "listed explicitly for clarity" parenthetical replaced with the MSRV-fragile-name rule; CHANGELOG `[Unreleased]` gained the entry. pma committed it as `adfc770` with a descriptive message and **CI + Nix are green on the pushed commit** (48933057121 / 48933057174).
5. **Nine verified items closed in the 08-04 report's §f** (lint removal ×2, push + CI green ×2, the lint-name fragility audit, the rustdoc warning, the dual-name alternative as superseded, the two uncommitted-review items); items 5 (visual mermaid render) and 6 (daemon revert investigation) remain honestly open. The 07-54 report's §e1 (MSRV-aware `cargo update`) closed as done with the live-verified prediction.
6. **TODO_LIST modernized and extended:** the MSRV row now says 1.87, carries the real pin list (ctutils unpinned), and records the live detonation; three new rows created (gate clippy on the pinned MSRV toolchain; triage the open dependabot PRs; run the publisher-ownership sweep once approved); two more added in this pass (audit-all drain batches; deliberate flake re-locks).
7. **The audit-all pool is a matcher-sensitive quantity — discovered tonight, escalated to the owner.** After the wrapper gates went green (pool 631, all ten docs-gates PASS at ~04:00), this report's TODO_LIST/CHANGELOG additions (5 new rows + 1 bullet, pure additions swept by the daemon as commits 93baad2 / 0814aba / da72988) pushed shared tokens' document frequency over the matcher's genericity threshold — the same "(DF 38, generic)" class the gate itself flags as "coincidence, not a harvest" — and ~50 historical items de-harvested (pool 631 → 681; cross-checked: both the current and a day-old docs-gates binary agree, HEAD-without-the-additions measures 631, the bisect across overnight commits reproduces every step). The items are the same historical debt; none of it is new. Raising `audit_max` is forbidden by the ratchet rule; draining 50 items is beyond tonight's scope — so the battery is honestly RED on audit-all and the handling is owner input (§g1). Everything else stays green: freshness, annotate, routing, cadence, stub, citations, stamps, vocabulary, agents all PASS on the final tree.
8. **The foreign `flake.lock` re-lock investigated:** commit `c1203c3` (daemon sweep, 17:34, author unknown) bumps the nixpkgs + rust-overlay inputs. Diff reviewed; `nix flake check` evaluates cleanly with every derivation enumerated (devShells ×4, package, checks ×6, apps ×2, formatter). Unpushed; CI will confirm on push.

## b) PARTIALLY DONE

1. **`resolver = "3"`**: the TODO_LIST row is modernized with tonight's live evidence, but adoption is the owner's call (§g1). Until then, full `buildflow --fix` runs stay expected-red on nix-build.
2. **Dependabot PR hygiene**: PR-32 is fully diagnosed with a one-command merge path (lock refresh on the branch); PR-30 (parking_lot major) is the same shape; the triage row exists. Actual merge/close decisions pending (§g2).
3. **The audit-all backlog drain**: 636 → 631 this session (net five, via closures that were honest first), but the oldest-first batches have barely begun.
4. **The audit-all pin is blocked on an owner ruling.** Pool 681 vs pin 631 after the DF-threshold shift (§a7). The ratchet rule forbids raising; honest draining of ~50 items is a bounded work item, not a decision I can make. Everything else in the battery is green on the final tree.

## c) NOT STARTED

1. `cargo supply-chain publishers` — the AGENTS.md-mandated sweep after lockfile changes; blocked on yolo-mode approval of `cargo install cargo-supply-chain --locked` (the lockfile changed again tonight).
2. The clippy-on-pinned-toolchain gate in CI (row exists; not built). Tonight proved the class it would catch: manifest-lint fragility is invisible to stable-toolchain gates.
3. macOS coverage stand-in (carried owner question; zero macOS CI since the fleet policy change).
4. BuildFlow host-infra: state-DB vacuum, binary rebuild (carried).
5. The minor dependabot PRs (proptest 1.12 conflicts with the MSRV pin; rand, thiserror, aes-gcm) — fold into the triage row's outcome.
6. v0.6.1 release prep (row exists; CI + verify-gate are green, so the soak clock is the remaining gate).

## d) TOTALLY FUCKED UP

1. **Announced a wrong root-cause hypothesis before falsifying it.** The interrupted session's basename-matching theory for the publish trigger was retired the moment I ran `gh pr diff 32` — one command that could have run before any narrative existed. The wrong theory had already been written into session notes as likely.
2. **Broke audit-all with a living-doc edit and then chased the wrong suspect.** Changing `rust-version = "1.86"` → `1.87` in TODO_LIST destroyed a coincidence anchor and pushed the pool one over the pin (636 > 635). I then spent two gate rounds on the WRONG item (the 07-54 MSRV item) because I read only `tail -3` of the failing gate — the gate's own diagnostic naming the culprit (`tokens never share one living line: ... unchecked_time_subtraction ... rust-version 1.86`) was printed the entire time. The honest 07-54 closure stayed (its prediction was genuinely live-verified), but it contributed zero to the fix.
3. **Ran a mutating tool as a verification instrument, knowing better.** Full `buildflow --fix` was started hours after documenting (as §e1) that its cargo-update step re-breaks the MSRV pins. The resulting nix-build failure was self-inflicted and predictable; a check-mode or per-tool run was the right instrument. The excellent resolver-3 evidence was luck, not judgment.
4. **Rule-1 violations in a single arc:** `git restore` fired without the hook's declared-intent prefix (blocked); a stash bisect launched without a fresh `git status` ("No local changes to save" — pma had committed everything); both manifests hit edit-before-View rejections. Fresh status before every git/file operation would have saved four round trips.
5. **Mangled tool calls:** one malformed todos JSON plus a mangled bash parameter blob in the same message batch; cost a retry and printed garbage.
6. **Report churn:** four separate edit rounds on the 18-48 report interleaved with gate runs; its "Verification basis" line went stale twice and had to be re-synced against fresh state each time.
7. **The systemic miss (inherited and confirmed):** no gate anywhere ran clippy on the pinned toolchain, so a silently-unenforcing lint listing survived roughly four months and was found by a docs-gate diagnostic accident, not by the verification discipline. Now rowed, not yet built.

## e) WHAT WE SHOULD IMPROVE

1. **Read the FULL output of a failing gate before theorizing.** The audit-all diagnostic answered the question outright; `tail -3` hid it.
2. **Cheap falsification first.** One `gh pr diff` beats a root-cause paragraph; order every hypothesis by the cost of the command that kills it.
3. **Never run mutating buildflow on this repo until `resolver = "3"` lands** — verify-gate + per-tool `buildflow -s <tool>` runs verify without mutating. (Also recorded as 18-48 §e10.)
4. **Run audit-all after ANY TODO_LIST/ROADMAP/CHANGELOG edit.** Coincidence anchors flip items silently in both directions; the pin's monotone-down rule means a silent +1 turns into a red gate hours later.
5. **Fresh `git status` immediately before every git operation.** pma sweeps continuously; three of tonight's frictions were stale-state operations.
6. **Batch report edits at phase boundaries** — write once per phase with the final evidence, not incrementally per result.
7. **Prefer verify instruments that cannot mutate the tree.** If the only full-run instrument mutates, run it in a worktree or accept expected-red and say so up front.
8. **When a gate's number contradicts the model, the discrepancy IS the lead.** Reconcile before proceeding; tonight's 635-vs-633 gap was the thread that unraveled the lint landmine.
9. **Machine-checkable lint posture:** the MSRV-clippy gate (row exists) turns the E0602 class from a docs-forensics accident into a red build.

## f) Up to 50 things we should get done next (prioritized)

**P0 — close out tonight's arc**
1. ~~Confirm CI + Nix green on master after the lint-removal push.~~ done — CI 48933057121 + Nix 48933057174 success on `adfc770`.
2. Owner decision: adopt `resolver = "3"`. **→ routed to TODO_LIST.md** ("Make `cargo update` MSRV-aware (`resolver = "3"`)")
3. Owner decision + execution: dispose of PR-32 (zstd major) and PR-30 (parking_lot major) — merge after lock refresh or close for a controlled bump. **→ routed to TODO_LIST.md** ("Triage the open dependabot PRs")
4. ~~Approve + run the publisher-ownership sweep.~~ blocked pending approval — row created and re-pointed. **→ routed to TODO_LIST.md** ("Run the publisher-ownership sweep once approved")
5. Build the clippy-on-pinned-toolchain gate. **→ routed to TODO_LIST.md** ("Gate clippy on the pinned MSRV toolchain")
6. ~~Verify the foreign `flake.lock` re-lock evaluates cleanly.~~ done — `nix flake check` enumerates every derivation and passes (6s, store-cached; full traversal re-confirmed). CI confirmation on push is automatic. <!-- fresh:skip: push-triggered CI is the remaining check and fires on its own -->
7. Make flake re-locks deliberate. **→ routed to TODO_LIST.md** ("Re-lock flake inputs deliberately")

**P1 — hardening**
8. HashMap-key tests. **→ routed to TODO_LIST.md** ("HashMap-key tests for `FlushPolicy` + `DurabilityPolicy`")
9. Pin the exact jscpd version in CI. **→ routed to TODO_LIST.md** ("Pin the jscpd version in CI")
10. Tighten the jscpd threshold to 1.5%. **→ routed to TODO_LIST.md** ("Tighten the jscpd threshold to 1.5%")
11. `cargo bench --no-run` compile gate in CI. **→ routed to TODO_LIST.md** ("`cargo bench --no-run` compile gate in CI")
12. ~~Keep the audit_all ratchet monotone-down.~~ done — 636 → 631 across this session; never raised. **→ routed to TODO_LIST.md** ("Drain the audit-all backlog oldest-first in bounded batches")

**P2 — docs debt**
13. Oldest-first audit-all drain batches (row above); run `docs-gates freshness . --margins` after living-doc edits; keep the AGENTS.md budget; fold the MSRV-lint lesson into CONTRIBUTING — done today (the fragile-name rule now lives there).

**P3 — release**
14. v0.6.1 via docs/RELEASE.md once the soak rule is respected (CI + verify-gate green; crates.io/docs.rs render check after). **→ routed to TODO_LIST.md** ("Prepare the next release (v0.7.0 — minor, not v0.6.1)") — arrow re-pointed 2026-12-12 evening: the release review ruled the unreleased MSRV bump (1.86 → 1.87) a minor per the runbook semver table, so the row now names v0.7.0.

**P4 — parked**
15. The parked ideas (envelope v2, streaming AEAD, async I/O non-goal, blake3, bench history, public-api gate, BuildFlow-side items) live in ROADMAP and the 18-48 report's P4 list — done moving them there on 2026-12-11; nothing new parked tonight except the two new rows above.

## g) Questions I CANNOT figure out myself

1. **The audit-all pin vs the DF-threshold shift:** the pool moved 631 → 681 purely because tonight's TODO_LIST/CHANGELOG additions pushed shared tokens over the matcher's genericity threshold, de-harvesting ~50 historical items (§a7 — same debt, no new items). Options as I see them: (a) I drain ~50 items oldest-first until the pool is back under 631, (b) you approve a one-time pin adjustment to 681 with the shift documented as matcher-sensitivity, not debt, or (c) you rule the DF-threshold behavior a docs-gates bug and I file it upstream (verify-before-filing first). Which?
   > **Answered 2026-12-12 late evening (option a, plus a correction):** the 681 figure came from the stale deployed docs-gates 36c8a7c — the current matcher (GitHub main 8357a8f, exact-route fix) measures 656, and a scratch-test reproduction proved the exact-route judging resolves the freshness reds outright. A drain batch annotated all 40 open items in the five 2026-07-19 archived reports with inline verified verdicts → pool 614, under the 631 pin, all ten gates green. No pin was raised; remaining drain continues oldest-first (TODO_LIST row). The stale-binary deployment gap is rowed, not pinned around.
2. **`resolver = "3"`:** tonight's live evidence (cargo-update re-broke the pins, nix printed the exact `--precise` remediation, manual restore required) makes the case stronger than yesterday. Add `[workspace] resolver = "3"` to Cargo.toml now, or keep resolver 2 and manual re-pinning?
3. **The major-bump PRs:** PR-32 (zstd 0.14, compiles + full CI green on the branch, missing only the root lock refresh) and PR-30 (parking_lot 0.13, same shape) — shall I prepare them for merge (refresh the lock, push), or close them in favor of a controlled manual bump you review? Dependency majors are your call. (The macOS-coverage question stays carried in ROADMAP "Open questions".)
