# prompt-kin-2026-12-18

The kin corpus, new with this change. It has four cases in Ward Office 12, a
look around and a greeting, each played twice: once where the player calls
Halkett Rowe "uncle" (`characters.called`), and once where nobody is called
anything. When a person the player calls something is named in a narrator
request, the engine now adds two lines right after who is here:

    The player calls Halkett Rowe "uncle": name him "your uncle" in the telling, "Uncle" when the player speaks to him.
    Anyone else keeps their own name.

Bought at four repetitions on `mistralai/mistral-medium-3-5` with engine
`98bb0d9`. The before side, `prompt-kin-2026-12-18-before`, was bought the same
day on the same model with engine `2aa4892`.

Request identity `v1:e57ff4d1a2c0e39c` -> `v1:dda1bb4e813d646e`. No other
corpus's request identity moved, because no other corpus calls anybody
anything.

## Verdict

Every check reads unchanged NOISE. Median latency 0.96s -> 0.85s reads REAL
(better). Words 42 -> 43 and output tokens 209 -> 209.

Read by hand:
- With the uncle: before, he is "Sub-Inspector Rowe" or "Rowe" in 8 of 8. After,
  he is "your uncle" in 8 of 8, and the look still tells his grey coat and
  seal in 4 of 4.
- With nobody called: "Rowe" on both sides, 16 of 16.
- One after passage was flagged `item_not_held` twice: "the filing press and
  ward stamp lie within reach, and the daybook under your hand...". The
  daybook is the player's own and the other two lie there. The median is
  0.000 on both sides.

Cost: 16 calls, $0.0225 (before $0.0271). The warm-up call records no tokens.
