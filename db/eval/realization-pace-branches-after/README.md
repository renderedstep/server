# The branch requests after a pace became 0.75 m

The current baseline for the realization bench's seven staged ("branch") cases: their full requests, which `bin/rails engine:vectors` exports as the engine's kept realization requests.
- Model: `mistralai/mistral-medium-3-5`, four repetitions, the seven staged cases only.
- It is `Eval::Realization::BRANCH_BASELINE`. Its before side is `realization-branches-2026-12-20-coming-in`, the same seven cases on the same model.
- `Eval::Realization::BASELINE` stays `realization-2026-10-29-dressed`.

**What moved.** `Location::Box::METRES_PER_PACE` went from 1.5 to 0.75, and walking from 60 to 100 paces a minute. No size table changed, so every room keeps its paces; only the metres the room writer is told halve. For example, `This room is 6 by 4 paces -- about 9 by 6 metres.` is now `This room is 6 by 4 paces -- about 5 by 3 metres.`
- Six of the seven staged requests moved, all interior rooms: `branch-quest-reach-location`, `branch-quest-speak-to`, `branch-quest-hold-item`, `branch-named-siblings`, `branch-saturated-items`, `branch-geometry-stairs`.
- `branch-restored-conversation` did not.
- branch request identity: `1e6bb79d01b10d4a` -> `7cf34d065fe7b1c2`.

**Verdict.** `rake eval:realization_compare BEFORE=realization-branches-2026-12-20-coming-in AFTER=realization-pace-branches-after`: every check is NOISE. The three unstaged `interior-room` cases that also moved (`quay-*`) were bought both sides, four repetitions each, and every check is NOISE there too. Those two sets are not kept.

## Cost

`receipts.json`: 28 calls, every one answered, 0.141396 USD from the readings' tokens at 1.50 / 7.50 USD per million.
