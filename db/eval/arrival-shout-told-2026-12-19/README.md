# arrival-shout-told-2026-12-19

The shout corpus (`test/fixtures/files/arrival_shout_corpus.json`, `Eval::Arrival::Shout::Stage`) on engine `1c342da`. This was the first of two changes, measured one at a time. It adds the exception sentence to the rule on who is here, sent only where the arrival carries "## After You Come In":

    - Anyone listed above is here; write them as already present, not as
      arriving. Do not add a person who is not on that list. The one exception
      is "After You Come In" below: tell each line of it as it says

The block itself is unchanged.

The cases:
- `heard`: the request goes `v1:5feb906bfbf6f378` (`arrival-shout-after-2026-12-18`) -> `v1:85fb2d364c895e04`.
- `far`: the request is unchanged, `v1:93e3f770d2fd6fa7`.

There are two cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`).

## Verdict

`rake eval:arrival_compare BEFORE=arrival-shout-after-2026-12-18`, NOISE at four repetitions:
- `description.shout_missing` goes 0.5 -> 0.0.
- `summary.shout_missing` goes 1.0 -> 0.0 (median).
- `unheard_told` stays 0.

Read by hand:
- **heard:** the shout is told in 4 of 4 descriptions and 4 of 4 summaries, and nobody comes into the room.
- **far:** named in 0 of 8.

The engine ships this sentence together with the summary clause, which the walk-in needed (`arrival-seen-told-2026-12-19`). Both together were measured as `arrival-shout-told-b-2026-12-19`.

Cost: 8 calls, $0.014307 at the provider's billed cost.

This set was bought in the same run as `arrival-seen-told-2026-12-19`, on one budget ledger. Its `budget.entries` keeps only its own 8 entries. The seen corpus's 8 are in that set.
