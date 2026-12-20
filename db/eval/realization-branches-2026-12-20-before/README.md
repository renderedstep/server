# The branch requests before the room you come in by was told what its place promised

The before side of `realization-branches-2026-12-20-coming-in` (`Eval::Realization::BRANCH_BASELINE`), bought on the same model so the "Coming Into" block is judged on one model.
- Model: `mistralai/mistral-medium-3-5`, four repetitions, the seven staged cases only (`CASES=`), the same settings as the after side.
- It is `Eval::Realization::BRANCH_BEFORE`.
- Corpus `596fc3eea4d43a02`, the after side's.
- Branch request identity `abe79ab4faf3bea5`: the requests `realization-2026-10-29-dressed` recorded, before the block. The after side's is `1e6bb79d01b10d4a`.
- The instructions (`d43b9ecd17181013`) are the after side's.

Bought at server `b6f7e63` (engine `d7d4fed`), with `#{coming_in}` taken out of `Location::Generator#detail_prompt` for the run only. Nothing else in the tree differed; the request identity above is the check that the requests were the old ones.

## Reading it

```
bin/rails eval:realization_compare BEFORE=realization-branches-2026-12-20-before AFTER=realization-branches-2026-12-20-coming-in
```

The prose itself is in `readings.json.gz` on both sides, under each reading's `answers.detail.description`.

## Cost

`receipts.json`:
- 28 calls, every one answered.
- 0.136068 USD from the readings' tokens at 1.50 / 7.50 USD per million (the warm-up realization records no tokens).
- The shared key's credits moved 0.185831 USD across the run, warm-up included. That is an upper bound.
- Cap: 0.30 USD.
