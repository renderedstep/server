# arrival-seen-told-2026-12-19

The seen corpus (`test/fixtures/files/arrival_seen_corpus.json`, `Eval::Arrival::Seen::Stage`) on engine `1c342da`. This was the first of two changes, measured one at a time. Engine `1c342da` adds one sentence to the rule on who is here, sent only where the arrival carries "## After You Come In":

    - Anyone listed above is here; write them as already present, not as
      arriving. Do not add a person who is not on that list. The one exception
      is "After You Come In" below: tell each line of it as it says

The block itself is unchanged.

The cases:
- `follow`: the request goes `v1:fce7bd03e5b1aa14` (`arrival-seen-after-2026-12-18`) -> `v1:94fa2882462d4e22`.
- `unseen`: the request is unchanged, `v1:93e3f770d2fd6fa7`.

There are two cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`).

## Verdict

`rake eval:arrival_compare BEFORE=arrival-seen-after-2026-12-18`: `description.follow_missing` stays at 0.5. NOISE.

Read by hand:
- **follow:** Tobin steps in behind the player in 2 of 4 descriptions. In the other 2 he "lingers near the far wall" or "lingers just behind", already there. Every summary still has him "already present".
- **unseen:** named in 0 of 8.

The sentence alone does not move the walk-in. The summary clause measured on top of it, `arrival-seen-told-b-2026-12-19`, is what the engine ships.

Cost: 8 calls, $0.0138615 at the provider's billed cost.
