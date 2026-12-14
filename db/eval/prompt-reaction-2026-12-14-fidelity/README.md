# prompt-reaction-2026-12-14-fidelity

The reaction corpus, new with this change: the player puts on (or takes off) a
thing while somebody asks for it. The turn shows the game's own line for the
act and asks the narrator only for what else happened. Bought with the
narrator's fidelity wording at four repetitions on
`mistralai/mistral-medium-3-5`. The before side,
`prompt-reaction-2026-12-14-fidelity-before`, was bought the same day on the
same model, on server `18c09f8a` with engine `7774de2`.

Request identity `v1:58f6520904310587` -> `v1:15d66c58e11e0240`.

## Verdict

Every check is unchanged NOISE. `item_not_held` is 0.500 on both sides: it
flags the remove case's "asks for your office coat", where nothing changes
hands, so it is a misfire. Reported: words 86 -> 7, latency 1.46s -> 0.62s.

Read by hand:
- Before: all 8 readings retell the act and pad it out, and the wear case
  invents a quote ("Those will do") 4 of 4.
- After: all 8 are exactly the recorded ask: "Sub-Inspector Rowe asks you for
  spectacles." / "Sub-Inspector Rowe asks for your office coat."

Cost: 9 calls with the warm-up, $0.0112 (before $0.0188).
