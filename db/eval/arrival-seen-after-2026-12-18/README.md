# arrival-seen-after-2026-12-18

The arrival bench's staged walk from the market into the counting house, with Tobin Reyes in the market and one act of his settled on the same turn (`test/fixtures/files/arrival_seen_corpus.json`, `Eval::Arrival::Seen::Stage`):
- `follow`: Tobin walks into the counting house after the player. The engine now tells this in a block after the records:

      ## After You Come In
      Recorded by the game. Narrate each after your arrival, in the order given: whoever walked in comes in after you.
      Tobin Reyes walked out of Market to Counting House and is no longer in Market.

- `unseen`: Tobin picks up the tin lantern in the market. Nobody walking in saw it, so it is not in the arrival at all.

There are two cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`). The `model` label in `arrival.json` is the arrival study's, as on every arrival set. Engine `aaeda54`.

The before side, `arrival-seen-before-2026-12-18`, uses the same staged rows on engine `f27eaf8`. There, Tobin is listed among who is here and nothing says he came in. The `unseen` request is the same on both engines: `v1:93e3f770d2fd6fa7`. The `follow` request goes `v1:fab6d6fd419a6ceb` -> `v1:fce7bd03e5b1aa14`.

## Verdict

`rake eval:arrival_compare`: `description.follow_missing` goes 1.0 -> 0.5. It is NOISE at four repetitions; every other reading is unchanged.

Read by hand:
- **follow, before:** Tobin "lingers near the far wall" in 4 of 4, already there.
- **follow, after:** he "steps in behind you" in 2 of 4. In the other 2 he is still "lingering near the far wall". Every summary, on both sides, has him "already present". The who-is-here block still tells the writer to write everyone listed as already present, so this half is expected.
- **unseen:** the lantern and Tobin are named in 0 of 8 descriptions and summaries, on both sides.

Cost: 8 calls, $0.013431 at the provider's billed cost (before: 8 calls, $0.013545).
