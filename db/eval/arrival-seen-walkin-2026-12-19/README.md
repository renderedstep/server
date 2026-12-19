# arrival-seen-walkin-2026-12-19

The seen corpus (`test/fixtures/files/arrival_seen_corpus.json`, `Eval::Arrival::Seen::Stage`) on engine `dd78a5e`. This set is `Eval::Arrival::Seen::BASELINE`. It is judged against `arrival-seen-walkin-before-2026-12-19`, which is the same corpus on engine `3996930`.

## The engine change

In a playtest, Annis followed the player up a ladder and back down. Each arrival prompt told her three ways that cannot all be true:
- she was listed under "Who Is Here" and in "Also here";
- "Since You Were Last Here" said "Annis Marsh is no longer here.";
- "After You Come In" told her walking in.

The narrator wrote "your mother is gone" with her standing in the room.

Engine `dd78a5e` tells somebody who walks in after the party only under "After You Come In". They are left out of "Who Is Here", out of "Also here", and out of any change found since the last visit. No sentence or header text changes. An arrival nobody walks in behind is byte-identical.

## The cases

The corpus gains three returns to the counting house:
- `follow_back`: the player left Tobin there; he follows them back in. This is the playtest's ladder.
- `follow_new`: Tobin was not there last time; he follows the player in.
- `stay_behind`: the player left Tobin there; he stays in the market. Nobody walks in, and "Tobin Reyes is no longer here." is a true change.

Request identities, `3996930` -> `dd78a5e`:
- `follow`: `v1:3bf1438760a253d8` -> `v1:dc317bd497719a45`
- `follow_back`: `v1:217ecd446504dc0e` -> `v1:f76242ed27fef96e`
- `follow_new`: `v1:04212cdec6a2da5b` -> `v1:f76242ed27fef96e`, the same request as `follow_back`
- `unseen`: unchanged, `v1:93e3f770d2fd6fa7`
- `stay_behind`: unchanged, `v1:906e401c6e65a636`

The staged request computes "since" with the follower's act already applied; the engine's move computes it before. So the before side differs from the playtest. For `follow_back`, the old prompt lists Tobin as present and walking in, but has no "no longer here" line. For `follow_new`, the old prompt says "Tobin Reyes is here now, and was not before." On `dd78a5e`, both orderings build the same request.

There are five cases at four repetitions each. Every call was answered by `mistralai/mistral-medium-3-5` (`Eval::Arrival::Budget::MODEL`).

## Verdict

Read by hand, before -> after.

**Tobin told as gone.** No follower is told as gone or no longer here: 0 of 12 descriptions and 0 of 12 summaries on either side. The `follower_told_gone` cue agrees.

**follow_new.** Before, Tobin was already standing beside Maren in 4 of 4 descriptions, written as the change the player finds. He walked in, in 0 of 4, and every summary had him both "now present" and walking in. After, he walks in after the player in 4 of 4 descriptions and 4 of 4 summaries, and is never already there.

**follow_back.** He walks in, in 4 of 4 descriptions on both sides. Before, one summary had him both present and arriving. After, every summary has him arriving only.

**follow.** He walks in, in 3 of 4 descriptions on both sides:
- Before, one description had him "lingering nearby", already present.
- After, one description leaves him out, while its summary tells him arriving.
- Every summary on the after side has him arriving from the market.

**stay_behind.** The request is unchanged. Tobin is told gone in 4 of 4 descriptions and summaries on both sides. The `stayed_behind_missing` cue counts 2 of 4 because it misses "absence".

**unseen.** The lantern is named in 0 of 8.

The `follow_missing` cue undercounts: it misses "strides in" and "steps through the doorway".

Cost: 20 calls, $0.034911 at the provider's billed cost.
