# prompt-ending-2026-12-14-fidelity

The ending corpus, bought with the narrator's fidelity wording at four
repetitions on `mistralai/mistral-medium-3-5`. It replaces
`prompt-ending-dressed-after` as the ending's current baseline. See
`prompt-2026-12-14-fidelity/README.md` for what changed. The ending's own
instructions did not change; its moment did ("The turn before this one:" and
the labelled earlier narration).

No before side was bought on this model. Judged against the kept
`prompt-ending-dressed-after`, which was bought on `mistral-medium-3.1`, so
model and prompt both changed:

- every check is NOISE;
- `unrecorded_departure` 0.000 -> 0.083 is WORSE, NOISE: two readings of
  `ending-take-the-ring` ("The iron gate groans shut behind you ...");
- latency 2.93s -> 1.91s and output tokens 1130 -> 667 read REAL (reported).

No refusal, failure or truncated ending.

Cost: $0.0794. The ending bench records no tokens for its warm-up.
