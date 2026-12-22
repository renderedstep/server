# prompt-ending-pace-after

The ending corpus, bought once a pace became 0.75 m (`Location::Box::METRES_PER_PACE`), at four repetitions on `mistralai/mistral-medium-3-5`. It replaces `prompt-ending-2026-12-14-fidelity` as the ending's current baseline. No wording changed: the ending's moment tells each laid-out room's size in metres, and those numbers halved (`about 9 by 6 metres` became `about 5 by 3 metres`).

Judged against `prompt-ending-2026-12-14-fidelity`, the same corpus on the same model:

- every check is NOISE;
- `unrecorded_departure` 0.083 -> 0.000, NOISE;
- latency 1.91s -> 1.62s reads REAL (reported, not a check).

No refusal, failure or truncated ending.

Cost: 24 calls, $0.0788 from the readings' tokens. The ending bench records no tokens for its warm-up.
