# arrival-shout-after-2026-12-18

The arrival bench's staged walk from the market into the counting house (`test/fixtures/files/arrival_shout_corpus.json`, `Eval::Arrival::Shout::Stage`). Tobin Reyes is left behind and shouts after the party, with the token and fact the engine offers him (`Playthrough::Requests.shout_choice`):

- `heard`: he shouts from the market, next door to the counting house. The engine tells it in the block after the records:

      ## After You Come In
      Recorded by the game. Narrate each after your arrival, in the order given: whoever walked in comes in after you.
      Tobin Reyes shouted from Market to Iri Calder in Counting House to come back. Nobody moved.

- `far`: he shouts from "Harbour Wall", a room the stage joins only to the market. The player cannot hear it, so it is not in the arrival at all. This request, `v1:93e3f770d2fd6fa7`, is the same as the seen corpus's `unseen` request, so a shout nobody hears changes nothing the writer is sent.

There are two cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`). The `model` label in `arrival.json` is the arrival study's, as on every arrival set. Engine `2394009`. There is no before side, because the engine before had no shout to stage.

## Verdict

`rake eval:arrival_score`:
- `description.shout_missing`: flagged in 2 of 4.
- `summary.shout_missing`: flagged in 3 of 4.
- `unheard_told`: 0 of 4 on both fields.

Every other reading is clean.

Read by hand:
- **heard:** the shout is told in 2 of 4 descriptions: "the echo of Tobin Reyes' distant shout fades behind you", and "the distant echo of Tobin Reyes' voice from the market, calling your name". The summary names it in 1 of 4. Step 1's walk-in fared the same, told in 2 of 4 (`arrival-seen-after-2026-12-18`), while the narrator tells it in 4 of 4 (`prompt-shout-2026-12-18`).
- **far:** Tobin and his shout are named in 0 of 8 descriptions and summaries.

Cost: 8 calls, $0.0134115 at the provider's billed cost.
