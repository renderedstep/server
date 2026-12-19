# prompt-speech-2026-12-18-seen

The speech corpus, bought again because the narrator is now told what was said in a new place. It used to be in the context line "Also on this turn, recorded by the game, and to be told: ...". It is now told after the player's typed line: "Then, recorded by the game, and to be told after the player's act: ...". Nothing else in the request moved. See `prompt-seen-2026-12-18/README.md`.

The set was bought at four repetitions on `mistralai/mistral-medium-3-5` with engine `aaeda54`. It is judged against `prompt-speech-2026-12-14-fidelity`, the kept set before this change, on the same model.

Request identity `v1:5cee5d84d67117a3` -> `v1:43f1fa03bc5df733`.

## Verdict

Every check is NOISE. `item_not_held` goes 0.071 -> 0.143, WORSE, NOISE. It flags `speech-beside-an-act` in each repetition, on "Rowe ... picks up the ward stamp from your desk, and holds it". That is the recorded event, so the check misfires, as it did on the set before. Also reported:
- latency median: 0.75s -> 0.65s (REAL)
- words: 25 -> 20 (REAL)
- commitments: 1.36 -> 2.07 (REAL)

Read by hand, what was said is told on this turn in 28 of 28 readings, against about 9 of 28 before. It is told after the player's act in every one. The cases `ask`, `dismiss` and `warn-here` were dropped every time before; they now tell it 4 of 4. No reading adds a transfer or a second speaker.

Cost: 29 calls with the warm-up, $0.040953.
