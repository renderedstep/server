# The branch requests after the room you come in by was told what its place promised

The current baseline for the realization bench's seven staged ("branch") cases: their full requests, which `bin/rails engine:vectors` exports as the engine's kept realization requests.
- Model: `mistralai/mistral-medium-3-5`, four repetitions, the seven staged cases only.
- It is `Eval::Realization::BRANCH_BASELINE`.
- `Eval::Realization::BASELINE` stays `realization-2026-10-29-dressed`. That set still measures the 22 cases whose prompts did not move, and it is this set's before side for the seven that did.

**What moved.** The room a player walks into a laid-out place by is now told what the game already told them of that place: its teaser and its description, under "## Coming Into <place>". Before, it saw only its own stub, so the Shrine of the Many Names was written without the names its description promised.
- Six of the seven staged requests moved, all doorstep rooms:
  - `branch-quest-reach-location`, `branch-quest-speak-to`, `branch-quest-hold-item`
  - `branch-named-siblings`, `branch-saturated-items`, `branch-geometry-stairs`
- `branch-restored-conversation` did not.
- branch request identity: `abe79ab4faf3bea5` -> `1e6bb79d01b10d4a`.
- The 22 unstaged cases' prompt digest (`cee829a60a8515b1`) and the instructions (`d43b9ecd17181013`) did not move.

Bought at server `afadcf1` on engine `548cbf6`.

**Why the model moved.** `mistralai/mistral-medium-3.1`, which the 29-case baseline was bought on, is no longer served on OpenRouter: a run of all 29 cases failed every call and spent nothing. This set is therefore on the model the game ships with, and a figure read against the 3.1 set is a comparison across models as well as prompts. The full requests do not name the model; only the generated history of a retried case depends on it.

**The before side was not bought again.** A matched before side on 3-5 would cost as much again, which is past this purchase's cap.

## Cost

`receipts.json`:
- 28 calls, every one answered.
- 0.135672 USD from the readings' tokens at 1.50 / 7.50 USD per million (the warm-up realization records no tokens).
- The shared key's credits moved 0.195447 USD across the run, warm-up included. That is an upper bound.
- Cap: 0.30 USD.
