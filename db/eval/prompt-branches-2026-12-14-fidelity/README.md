# prompt-branches-2026-12-14-fidelity

The narrator branches corpus, bought with the narrator's fidelity wording at
four repetitions on `mistralai/mistral-medium-3-5`. It replaces
`prompt-branches-body-after-2026-10-02` as `Eval::Prompt::Branches::BASELINE`.
See `prompt-2026-12-14-fidelity/README.md` for what changed.

No before side was bought on this model. Judged against the kept
`prompt-branches-body-after-2026-10-02`, which was bought on
`mistral-medium-3.1`, so model and prompt both changed:

- every check is NOISE, and nothing is flagged in any pass;
- reported: latency 1.71s -> 0.72s, words 93 -> 20, commitments 2.65 ->
  0.85 (REAL).

Cost: 41 calls with the warm-up, $0.0368.
