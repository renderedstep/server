# The realization bench after a pace became 0.75 m

`Eval::Realization::BASELINE`: all 29 cases, four repetitions on `mistralai/mistral-medium-3-5`.

**What moved.** `Location::Box::METRES_PER_PACE` went from 1.5 to 0.75, so every interior room's size sentence halved its metres (`about 9 by 6 metres` became `about 5 by 3 metres`) and its paces stayed. The `interior-room` shape's prompt moved; no other shape did.

**The verdict is read on one model, from targeted sets.** The previous baseline, `realization-2026-10-29-dressed`, was bought on `mistral-medium-3.1`, which is no longer served. So the nine moved cases were judged on 3-5 with before and after sides of their own:
- the seven staged cases against `realization-branches-2026-12-20-coming-in` (see `realization-pace-branches-after`): every check NOISE;
- the three `quay-*` interior rooms, bought both sides: every check NOISE.

Read against `realization-2026-10-29-dressed` anyway, across models: no check is REAL worse; `no_new_ground` 0.467 -> 0.400 reads REAL better.

One realization of 116 failed on a provider 503 (`RubyLLM::ServiceUnavailableError`).

## Cost

`receipts.json`: 232 calls, 1.114425 USD from the readings' tokens at 1.50 / 7.50 USD per million.
