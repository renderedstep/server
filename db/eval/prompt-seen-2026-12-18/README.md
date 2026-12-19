# prompt-seen-2026-12-18

The seen corpus, new with this change. It has one case, `seen-leave`: Halkett Rowe walks out of Ward Office 12 on the player's own turn, while the player types "turn a page of the daybook". The engine now settles everyone else's turn before the narrator is asked. It tells what the player saw after the typed line:

    The player types: turn a page of the daybook

    Then, recorded by the game, and to be told after the player's act: Halkett Rowe walked out of Ward Office 12 to The Supply Closet and is no longer in Ward Office 12.

Before this change, the same fact sat in the context, as "Also on this turn, recorded by the game, and to be told: ...".

The set was bought at four repetitions on `mistralai/mistral-medium-3-5` with engine `aaeda54`. The before side, `prompt-seen-2026-12-18-before`, was bought the same day on the same model with engine `f27eaf8`.

Request identity `v1:6d67a065f6467d71` -> `v1:6b3cf230961cf163`.

## Verdict

Every check reads unchanged NOISE. Commitments 1.0 -> 4.0 reads REAL.

Read by hand:
- Before: Rowe leaving is told in 0 of 4 passages. Every one tells only the page ("the ruled gap between four and five o'clock disappears beneath it").
- After: it is told in 4 of 4, after the player's act: "You turn a page of the daybook, and Halkett Rowe walks out of Ward Office 12 to the supply closet."

Cost: 5 calls with the warm-up, $0.00834 (before $0.005607).
