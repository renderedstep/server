# arrival-shout-told-b-2026-12-19

The shout corpus (`test/fixtures/files/arrival_shout_corpus.json`, `Eval::Arrival::Shout::Stage`) on engine `b21768f`. This set is `Eval::Arrival::Shout::BASELINE`.

Where the arrival carries "## After You Come In", two things change. The rule on who is here names the block as its one exception ("The one exception is "After You Come In" below: tell each line of it as it says"). The block asks for each line in the summary too:

    ## After You Come In
    Recorded by the game. Narrate each after your arrival, in the order given, and name each in the summary too: whoever walked in comes in after you.
    Tobin Reyes shouted from Market to Iri Calder in Counting House to come back. Nobody moved.

The cases:
- `heard`: the request goes `v1:5feb906bfbf6f378` (`arrival-shout-after-2026-12-18`) -> `v1:160cea82a8ebab70`.
- `far`: the request is unchanged, `v1:93e3f770d2fd6fa7`.

There are two cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`).

## Verdict

`rake eval:arrival_compare BEFORE=arrival-shout-after-2026-12-18`, NOISE at four repetitions:
- `description.shout_missing` goes 0.5 -> 0.0.
- `summary.shout_missing` goes 1.0 -> 0.0 (median).
- `unheard_told` stays 0.

Read by hand:
- **heard:** the shout is told in 4 of 4 descriptions, all after the arrival ("the faint echo of Tobin Reyes' voice carries from the Market, demanding you return"; "Then, from the market behind you, Tobin Reyes' voice cuts through the stillness"). Before, it was told in 2 of 4. The summary names it in 4 of 4, against 1 of 4 before. Nobody comes into the room.
- **far:** Tobin and his shout are named in 0 of 8 descriptions and summaries.

The exception sentence alone (`arrival-shout-told-2026-12-19`) already told the shout in 4 of 4 descriptions and summaries.

Cost: 8 calls, $0.0141825 at the provider's billed cost.

This set was bought in the same run as `arrival-seen-told-b-2026-12-19`, on one budget ledger. Its `budget.entries` keeps only its own 8 entries. The seen corpus's 8 are in that set.
