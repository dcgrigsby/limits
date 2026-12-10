---
schema: gc.build.review.v1
workflow:
  id: li-55wq
  formula: build-from-convoy
methodology:
  pack: gascity
  name: review
producer:
  formula: build-from-convoy
  stage: review
  attempt: 1
status: blocked
trace:
  upstream:
    - path: /Users/dan/limits/plans/epaper-usage-display/requirements.md
      hash: sha256:f2644a34966cf0ec0a6009876f1104a857b3fb8a6f199fc2df2d20fae9f45c03
    - path: /Users/dan/limits/plans/epaper-usage-display/implementation-plan.md
      hash: sha256:d5f284fbe6ede1a2825f2162af0c324a5d2499f5de87b5e047d9d7673f60d0bb
    - path: /Users/dan/limits/plans/epaper-usage-display/tasks.md
      hash: sha256:4b44c8d0bc1e709af77494ad6c54db453a743d7ee913dfdfd5687df2bb3695fc
      ids: [li-dzk, li-40j, li-hqm, li-rbm, li-zuc, li-z75, li-56s, li-an0, li-eg8, li-498, li-v28, li-qx6]
    - path: /Users/dan/limits/plans/epaper-usage-display/build/implementation-summary-li-55wq.md
      hash: sha256:cca10b51204970f925f9e2e21372a4b83e9cb61e78b12fa347994a14a2c1be08
    - path: /Users/dan/limits
      hash: git:192caeb
    - path: /Users/dan/limits/worktrees/li-dzk
      hash: git:f961009
    - path: /Users/dan/limits/worktrees/li-56s
      hash: git:7133c2e
  coverage:
    - id: li-dzk
      status: covered
      rationale: Reviewed in worktrees/li-dzk (192caeb..f961009, implementation 0c991a3). All acceptance criteria met; swift build and swift test (3 tests) pass. Not yet on master.
    - id: li-40j
      status: blocked
      rationale: Not implemented. prepare-worktree failed with dependency_not_integrated (li-dzk 0c991a3 is not on master), then implement failed 3/3 with work_dir_missing.
    - id: li-hqm
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-40j), then implement failed with work_dir_missing.
    - id: li-rbm
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-40j), then implement failed with work_dir_missing.
    - id: li-zuc
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-40j), then implement failed with work_dir_missing.
    - id: li-z75
      status: blocked
      rationale: Not implemented. Worktree created at bare master with no helper/; implement failed 3/3 with dependency_not_integrated.
    - id: li-56s
      status: covered
      rationale: Reviewed in worktrees/li-56s (192caeb..7133c2e, implementation 0324d21). All acceptance criteria met; vectors regenerate byte-identical, --help works, offline check passes. Not yet on master.
    - id: li-an0
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-z75), then implement failed with work_dir_missing.
    - id: li-eg8
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-an0), then implement failed with work_dir_missing.
    - id: li-498
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-eg8, li-hqm, li-z75), then implement failed with work_dir_missing.
    - id: li-v28
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-z75, li-rbm, li-hqm, li-zuc), then implement failed with work_dir_missing.
    - id: li-qx6
      status: blocked
      rationale: Not implemented. source_anchor_not_ready (waits on li-zuc), then implement failed with work_dir_missing.
---

# Implementation review: build-from-convoy li-55wq (convoy li-v5f)

- Review step: li-zrep (attempt 1), logical li-2kq2
- Reviewer: gc-wisp-7ufni (gc.implementation-reviewer), 2026-12-10T03:40Z
- review_mode: agent, interaction_mode: interactive. No questions were asked and no code was changed; ambiguity is recorded below.
- Review base: master 192caeb, which has no implementation commits.
- Review subject: the two passed items, read from their detached worktrees, as `implementation-summary-li-55wq.md` directs:
  - li-dzk (core-skeleton): `worktrees/li-dzk`, 192caeb..f961009. Implementation commit 0c991a3; the other 7 commits change only its task summary.
  - li-56s (core-spike-project): `worktrees/li-56s`, 192caeb..7133c2e. Implementation commit 0324d21; 7133c2e is a re-verification summary commit.
- Previous review reports: `review-report.md` (root li-4c6) and `review-report-li-ma7c.md` (root li-ma7c).

## Verdict

**blocked.**

The two items that passed are good. li-dzk and li-56s meet every acceptance criterion in `tasks.md`, and I re-ran each one's verification myself (see Verification). Neither needs changes before it is integrated.

The build as a whole cannot be approved, because 10 of the 12 decomposition items have no implementation. That is not a code defect that fix-loop-base could repair. The cause is the workflow: with `drain_policy=separate` and `push=false`, nothing merged li-dzk into master, so every item downstream of it started without `helper/` and failed. The next step belongs to the human: integrate the two passed items into master, then re-run build-from-convoy on li-v5f.

## Findings

| # | Severity | Finding | Evidence | Fix handoff |
|---|----------|---------|----------|-------------|
| F1 | blocker | 10 of 12 convoy items are unimplemented: li-40j, li-hqm, li-rbm, li-zuc, li-z75, li-an0, li-eg8, li-498, li-v28, li-qx6. | Drain li-a9iw ended `gc.drain_state=failed` (2 passed, 10 failed); see the table in `implementation-summary-li-55wq.md`. | Re-run build-from-convoy on li-v5f after F2. li-dzk and li-56s are closed, so the drain should start at li-40j. Not fix-loop work. |
| F2 | blocker | The passed work is not on master, so dependent items cannot build on it. li-40j and li-z75 failed with `dependency_not_integrated`, and the rest of the chain cascaded into `source_anchor_not_ready`. | `git merge-base --is-ancestor 0c991a3 master` → 1; same for 0324d21 → 1. master is 192caeb. | Human: merge li-dzk (f961009, or only 0c991a3) and li-56s (7133c2e, or only 0324d21) into master. `git merge-tree --write-tree f961009 7133c2e` merges cleanly. After merging, run `cd helper && swift build && swift test`, then `cd spike && uv run python gen_golden_vectors.py && git diff --exit-code ../helper/Fixtures/opendisplay`. |
| F3 | major (workflow) | The cause behind F1 and F2 is structural. A `separate` drain with `push=false` never integrates a passed item into the base branch, and dependents create their worktrees from master. Any convoy with a dependency chain will stall after its first layer. This is the fourth run of this convoy. | `gc.build.restart_blocker` on li-55wq; the "Root cause" section of the implementation summary. | Human or formula owner: add a merge-to-base step after each passed item, or create dependent worktrees from the dependency's commit. Otherwise expect to integrate by hand between dependency layers. |
| F4 | minor | Plan drift: the config-read vectors are synthetic. The plan's golden-vector item says "reassembly of a captured config read". `crowpanel-42` uses placeholder board fields, and `od-426-mono-kit` is built from Firmware_Unified presets with power fields set to 0. | `task-li-56s-summary.md`, "Remaining Risks"; `helper/Fixtures/opendisplay/README.md`. | Defer to hw-ble-spike: save a real capture with `push_test_image.py --save-config` into `helper/Fixtures/opendisplay/captured/` and add a Swift test against it. No change needed now. |
| F5 | info | For core-opendisplay-protocol (li-z75 downstream): the `.zlib` vectors were made with system libz 1.2.12 at level 6, windowBits 9, memLevel 8. li-dzk's CZlib test deflates at `Z_BEST_COMPRESSION`. A Swift encoder compared byte-for-byte with the `.zlib` files must use level 6 and memLevel 8; otherwise it should inflate its own output and compare, as the fixture README advises. | `task-li-56s-summary.md`, "Remaining Risks"; `CZlibTests.swift:75`. | Carry this into the core-opendisplay-protocol work. No change to the reviewed items. |
| F6 | nit | `spike/odspike.py` calls py-opendisplay's private `_get_packet_size`. This is safe while `uv.lock` pins 8.13.1, and the code documents it. | `task-li-56s-summary.md`, "Remaining Risks". | Regenerate and review the vector diff after any relock. No change now. |
| F7 | nit | `spike/.gitignore` duplicates li-dzk's root `.gitignore` entries (`.venv/`, `__pycache__/`, `*.py[cod]`) once both are merged. It does no harm, and its own comment says so. | `spike/.gitignore`; root `.gitignore:26-29` in li-dzk. | Optional cleanup during integration. |

Unresolved findings: F1, F2 and F3 (all need the human or the formula owner). F4 is deferred to the hardware spike. F5 to F7 are informational.

Drift observations: li-dzk matches the plan's "Repository layout": swift-tools-version 6.0, macOS 14, the CZlib system-library target linking libz, LimitsCore, LimitsBLE, LimitsApp, limits-statusline, limits-cli and LimitsCoreTests. `Package.resolved` is absent because the package has no dependencies, which is expected. li-56s matches the task spec: Python 3.13, `py-opendisplay==8.13.*` locked at 8.13.1, all four rotations, uncompressed and windowBits 9 transcripts, and config-read chunks with CRC16-CCITT. Its one plan deviation is F4. Both items made reasonable headless choices and recorded them in their task summaries. li-56s chose all four rotations and a generated PBM test card, and it records py-opendisplay's bytes where they differ from the protocol text: no 0x0046 IDENT, and the plain upload flow instead of PIPE_WRITE.

Unresolved ambiguity: li-dzk and li-56s are marked `covered`, even though their code is reviewed in worktrees rather than on the review base. The implementation summary names those worktrees as the review subject. The verdict is `blocked` rather than `changes_required`, because no finding is a code fix that fix-loop-base could apply. The step outcome is `pass` with verdict `blocked`, following the li-4c6 and li-ma7c precedent.

Fix-attempt count: 0. No review-fix loop has run for li-55wq.

### Coverage

| ID | Status |
|----|--------|
| li-dzk | covered |
| li-40j | blocked |
| li-hqm | blocked |
| li-rbm | blocked |
| li-zuc | blocked |
| li-z75 | blocked |
| li-56s | covered |
| li-an0 | blocked |
| li-eg8 | blocked |
| li-498 | blocked |
| li-v28 | blocked |
| li-qx6 | blocked |

## Verification

All checks below ran on 2026-12-10, about 03:30Z, in clean `git archive` exports under the session scratchpad, so the worktrees were not touched.

- li-dzk at f961009: `cd helper && swift build` → "Build complete!". `swift test` → 3 tests in 2 suites passed: "LimitsCore links and reports a version", "deflateInit2 with windowBits 9 round-trips through inflate", and "A stream with the default 32 KB window does not inflate with a 512-byte window". The round-trip test checks for the 0x18 zlib header (CINFO 1, a 512-byte window). That meets the acceptance criterion "calls deflateInit2 through CZlib with windowBits 9 and inflates the result again".
- li-dzk files: LICENSE (MIT), NOTICE (touchbar-layers MIT attribution at 39b9b2f), README.md, `.gitignore` (`.build/`, `.venv/`, release artifacts) and `.github/workflows/ci.yml` (macos-latest; swift build and swift test in helper/) all exist. CI itself was not run, because nothing has been pushed.
- li-56s at 7133c2e: `uv run --frozen python gen_golden_vectors.py` → "21 files … 0 written, 21 unchanged". `diff -r` against the committed `helper/Fixtures/opendisplay` → identical, so the output is deterministic.
- `uv run --frozen python push_test_image.py --help` → usage printed, exit 0, no hardware needed.
- `uv run --frozen python check_push_offline.py` → 8 PASS lines: uploads and saved configs match the committed vectors for crowpanel-42 uncompressed and od-426-mono-kit zlib9 and uncompressed, and claimed or session-required displays are refused.
- `spike/.python-version` = 3.13. `pyproject.toml` pins `py-opendisplay==8.13.*`, and `uv.lock` records 8.13.1.
- Integration: `git merge-tree --write-tree f961009 7133c2e` → exit 0, no conflicts. In li-dzk, `git check-ignore` does not match `helper/Fixtures/.../*.bin`, so the fixtures stay tracked, and it does match `spike/.venv/`.
- master: `git rev-parse --short master` → 192caeb. `git merge-base --is-ancestor` for 0c991a3 and 0324d21 → exit 1; neither is on master.
- The 10 unimplemented items have no code to review. Their status comes from `implementation-summary-li-55wq.md` (drain li-a9iw).
