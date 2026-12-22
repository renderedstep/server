# prompt-branches-pace-after

The narrator branches corpus, bought once a pace became 0.75 m (`Location::Box::METRES_PER_PACE`), at four repetitions on `mistralai/mistral-medium-3-5`. It replaces `prompt-branches-2026-12-14-fidelity` as `Eval::Prompt::Branches::BASELINE`. No wording changed: the narrator's moment tells each laid-out room's size in metres, and those numbers halved (`about 9 by 6 metres` became `about 5 by 3 metres`).

Judged against `prompt-branches-2026-12-14-fidelity`, the same corpus on the same model:

- every check is NOISE, and nothing is flagged in any pass;
- reported: latency 0.72s -> 0.68s, NOISE.

Cost: 41 calls with the warm-up, $0.0423 from the readings' tokens.
