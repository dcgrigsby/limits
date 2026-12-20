# Agent notes for Limits

## Verify a change

1. Run `cd helper && swift build && swift test`.
2. If `spike/` changed, also run `cd spike && uv run python gen_golden_vectors.py` and check that `git diff --exit-code -- helper/Fixtures/opendisplay` is clean.

## History

Gas City and Beads built parts of this project until 2026-12-20, when Dan stopped using both. Reports under `plans/` still mention them.
