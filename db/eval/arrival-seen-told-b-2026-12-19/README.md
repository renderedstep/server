# arrival-seen-told-b-2026-12-19

The seen corpus (`test/fixtures/files/arrival_seen_corpus.json`, `Eval::Arrival::Seen::Stage`) on engine `b21768f`. This set is `Eval::Arrival::Seen::BASELINE`.

Engine `b21768f` changes the arrival request only where it carries "## After You Come In". Two things change there.

The rule on who is here names the block as its one exception:

    - Anyone listed above is here; write them as already present, not as
      arriving. Do not add a person who is not on that list. The one exception
      is "After You Come In" below: tell each line of it as it says

The block asks for each line in the summary too:

    ## After You Come In
    Recorded by the game. Narrate each after your arrival, in the order given, and name each in the summary too: whoever walked in comes in after you.
    Tobin Reyes walked out of Market to Counting House and is no longer in Market.

The cases:
- `follow`: the request goes `v1:fce7bd03e5b1aa14` (`arrival-seen-after-2026-12-18`) -> `v1:3bf1438760a253d8`.
- `unseen`: the request is unchanged, `v1:93e3f770d2fd6fa7`.

There are two cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`). The `model` label in `arrival.json` is the arrival study's, as on every arrival set.

## Verdict

`rake eval:arrival_compare BEFORE=arrival-seen-after-2026-12-18`: `description.follow_missing` goes 0.5 -> 0.0, and `unseen_told` stays 0. Both are NOISE at four repetitions.

Read by hand:
- **follow:** Tobin comes in behind the player in 4 of 4 descriptions ("slips in behind you", "steps in just behind you"), against 2 of 4 before. Every summary tells him arriving from the market ("and Tobin Reyes arrives from Market"), against 0 of 4 before, when every summary had him "already present". The summaries still also list him among who is present.
- **unseen:** the lantern and Tobin are named in 0 of 8 descriptions and summaries.

The exception sentence alone is `arrival-seen-told-2026-12-19`. There, the walk-in stayed at 2 of 4 and every summary still had Tobin "already present", which is why the summary clause was added.

Cost: 8 calls, $0.0137895 at the provider's billed cost.
