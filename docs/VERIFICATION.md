# Verification discipline

The hard rules that keep "done" claims honest in this repo. They were
installed after three consecutive same-day sessions produced self-reviews
that claimed success without running the verification gate, fabricated
working-tree state, and invented baselines. They are non-negotiable for any
future agent (or human) working here.

1. **Never describe working-tree state without a fresh `git status` in the
   same message.** "8 files staged", "working tree clean", "all committed" —
   all of these require a literal `git status` invocation in the current
   response. Re-running `git status` costs 100 ms; the cost of being wrong is
   a misleading commit message, a broken push, or a false release claim.
2. **Never invent baselines.** Health scores, perf numbers, "was X, now Y",
   "previously N tests" — if you cannot cite the source of the "previous"
   value, say "first audit" or "no prior baseline" instead. Numbers without
   provenance are lies with extra steps.
3. **Line-number citations are banned.** Cite section names, item text, or
   commit hashes. Line numbers shift the moment any file above the citation
   is edited; they rot in the same session that wrote them.
4. **Run the verification gate before declaring work done.** The canonical
   gate is `scripts/verify-gate.sh` — all 19 gates by default: `fmt`,
   `clippy(default)`, `clippy(encryption)`, `clippy(fuzz)`, `test(default)`,
   `test(encryption)`, `doc`, `html_root_url`, `cargo-lock`,
   `cargo-lock-version`, `msrv-consistency`, `cargo-deny`, `cargo-audit`,
   `loom`, `lychee`, `changelog-links`, `actionlint`, `jscpd`, and
   `nix flake check`. Use `--list` to print all gate names or
   `--only=X,Y,Z` to run a subset. The script uses `set -euo pipefail` and
   captures real exit codes, so a failing gate cannot silently exit 0.
   Any claim that "tests pass" or "the build is green" must rest on a
   literal run of this gate (or the equivalent subset when a tool is
   unavailable) in the current session. The four basic commands (`cargo
   fmt`, `cargo clippy`, `cargo test`, `cargo doc`) are the minimal subset
   for fast iteration; the full gate is the source of truth for "done".
5. **The supply-chain gate is BOTH `cargo audit` AND `cargo deny check`.**
   They pull from different advisory sources in edge cases; running only
   one is not equivalent. The CI `supply-chain` job runs both; the local
   pre-commit gate must too.
6. **The loom gate is
   `RUSTFLAGS="--cfg loom" cargo test --features loom --test loom --release`.**
   Files gated by `#![cfg(loom)]` are invisible to `cargo test` by default
   and silently rot without this explicit invocation. The CI `loom` job
   enforces it. Coverage: the in-memory hot path, the `delete_acked` +
   `append` interleaving (exhaustive two-thread schedules via the
   `MockStore` injected through `open_with_store`), the scan-cache populate
   path, `segment_count` self-healing, and the `for_each_from` Phase 2
   snapshot + `iter_from` iterator. `flush`/`recover` stay covered
   statistically by the stress test `concurrency_4_writers_1_reader_10k_events`.
7. **Concurrency tests must use `FlushPolicy::Manual`.** With `Batch(4)` a
   stress test creates 20 000 segment files, causing pathological I/O under
   parallel test execution that hung CI for hours. `Manual` keeps items
   in-memory so the test stresses mutex contention, not the filesystem.
8. **Doctests that need `--features encryption` must be cfg-gated.** A
   `rust,no_run` fence referencing `AesGcmCipher` fails to compile under
   `cargo test` (default features). Use the hidden
   `#[cfg(feature = "encryption")] fn main() {}` pattern.
9. **Before `git tag` for a release, the most recent CI + Nix runs on the
   target branch must be green.** Run `gh run list --limit 4`. Local-only
   verification (rule 4) is NOT sufficient: v0.4.1 and v0.4.2 both shipped
   with a "verification gate" that never checked GitHub Actions, leaving
   CI broken for 48+ hours while status reports claimed "all green".
10. **CI-red is a stop-work condition.** If `gh run list --limit 4` shows
    red on the target branch, the first work item is "turn it green", not
    "add features on top." A release tag on an unverified commit is a lie
    of omission.

## Release-specific gates

See [RELEASE.md](RELEASE.md) for the full runbook. Release rules that
duplicate the discipline: never ship two releases in one day without a soak
period; never ship breaking changes without explicit owner approval; draft
GitHub release notes BEFORE pushing the tag (a tag-without-release window
breaks link checkers).

## Session-end checklist

Before writing any closing summary, status report, or "done" claim:

- [ ] `git status` — clean? Or has every modified/untracked file been
      explained?
- [ ] `git log --format='%h %ci %s' -10` — do the commits match what you
      think you did? (The auto-commit daemon sweeps files continuously; a
      heuristic "chore: auto-commit" may carry your edits.)
- [ ] Verification gate run with non-zero exit codes captured (rule 4)?
- [ ] `gh run list --limit 4` — is CI green on the target branch? (rule 10)
- [ ] Every doc claim that says "passes"/"verified"/"green" cites a commit
      hash or a literal command output from this session?
- [ ] No fabricated numbers — every "was X / now Y" has a citation or has
      been rewritten to "first audit" / "no baseline"?
- [ ] TODO_LIST updated for anything completed or partially completed?
- [ ] Release shipped? The owner must have explicitly approved the scope;
      never two releases in a day without a soak period.
- [ ] Before tagging: did `gh run list --limit 4` show the latest CI + Nix
      runs as `success`? (rule 9)
- [ ] GitHub release notes drafted BEFORE pushing the tag?

If any of these cannot be checked, the closing summary must say so
explicitly. "Working tree clean" without `git status` in the same response
is a process failure, not a shorthand.
