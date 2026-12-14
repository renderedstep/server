# prompt-speech-2026-12-14-fidelity

The speech corpus (somebody spoke up unasked), bought with the narrator's
fidelity wording at four repetitions on `mistralai/mistral-medium-3-5`. The
before side, `prompt-speech-2026-12-14-fidelity-before`, was bought the same
day on the same model. Before: server `18c09f8a` on engine `7774de2`. It
replaces `prompt-speech-2026-10-29-dressed` (on `mistral-medium-3.1`), which
stays as history. See `prompt-2026-12-14-fidelity/README.md` for what changed.

Request identity `v1:5f47190d8ae7378a` -> `v1:5cee5d84d67117a3`.

## Verdict

Every check is NOISE. `item_not_held` 0 -> 0.071 is WORSE, NOISE. It is two
readings of "You watch Sub-Inspector Rowe pick up the ward stamp from your
desk and hold it", which is the recorded event, so the check misfired.
Reported: latency 1.72s -> 0.75s, words 100 -> 25, commitments 3.79 -> 1.36
(all REAL).

Read by hand, the speech is told as happening on this turn in 9 of 28 readings
after, against 1 of 28 before. Before, the speech was often contradicted ("He
does not speak") or told as a warning that "lingers". After, it is never
contradicted. It is still dropped every time in `ask`, `dismiss` and
`warn-here`, where the player's own act is a look or a stand.

Cost: 29 calls with the warm-up, $0.0373 (before $0.0585).
