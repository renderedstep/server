# prompt-2026-12-15-claude-sonnet

The main prompt corpus at four repetitions on the opt-in prose route with the
larger Claude model: `MODELS=claude_hub:claude-sonnet-5-5` and
`TA_PROSE_EFFORT=low`, i.e. `claude-sonnet-5-5` through the owner's local Claude
hub with `ProseRoute.body` (`reasoning_effort: "low"`, `max_tokens: 1024`) on
every request. Same prompt version and corpus as the Mistral baseline
`prompt-2026-12-14-fidelity` and the Haiku set `prompt-2026-12-14-claude-haiku`
(corpus `dfd1756a8f1f91b8`, prompt `9711bf69212ef81e`, instructions
`fa0b93b00b4455f4`, request identity `v1:98e47d82cb248770`). Server
`fm/ta-claude-prose-route` at `4366f1a` plus the `TA_PROSE_EFFORT` setting,
engine `099be8b`. Taken with no OpenRouter or TypeSafe key in the environment.

**Why `low` and not `none`:** the hub refuses `reasoning_effort: "none"` for
this model with a 400 (it asks for a `thinking` type that it then ignores when
sent), so the route's default would fail every call. `low` is the least thinking
the hub will accept for Sonnet; the first run, at `none`, failed all 360 calls and
was not kept. Some of the output tokens below are that thinking, which the hub
does not stream.

This is the baseline a prompt change has to be judged against **if** the
route is turned on with Sonnet. The shipped model's baseline stays
`prompt-2026-12-14-fidelity`.

## Against Mistral, same prompt version (a model comparison)

`rake eval:prompt_compare BEFORE=prompt-2026-12-14-fidelity AFTER=prompt-2026-12-15-claude-sonnet`

```
  unrecorded_arrival         0.011 -> 0.000  BETTER    REAL (p=0.0286)
  item_not_held              0.022 -> 0.035  WORSE     NOISE
  take_denied                0.000 -> 0.028  WORSE     NOISE
  third_person_protagonist   0.000 -> 0.012  WORSE     NOISE
  every other check          unchanged       NOISE
  failures                   0 -> 4          WORSE     REAL (p=0.0286)
  cap_hits                   0 -> 5          WORSE     REAL (p=0.0286)
  latency_median             0.79s -> 2.41s  WORSE     REAL (p=0.0286)
  latency_p95                1.87s -> 4.91s  WORSE     REAL (p=0.0286)
  output_tokens              4420 -> 19475   reported  REAL (p=0.0286)
  words                      22 -> 63        reported  REAL (p=0.0286)
  commitments                1.578 -> 2.508  reported  REAL (p=0.0286)
```

## Against Haiku, same prompt version

`rake eval:prompt_compare BEFORE=prompt-2026-12-14-claude-haiku AFTER=prompt-2026-12-15-claude-sonnet`

```
  item_not_held              0.128 -> 0.035  BETTER    REAL (p=0.0286)
  pickup_invented            0.028 -> 0.000  BETTER    NOISE
  third_person_protagonist   0.039 -> 0.012  BETTER    NOISE
  failures                   1 -> 4          WORSE     REAL (p=0.0286)
  cap_hits                   1 -> 5          WORSE     REAL (p=0.0286)
  latency_median             1.61s -> 2.41s  WORSE     REAL (p=0.0286)
  latency_p95                2.40s -> 4.91s  WORSE     REAL (p=0.0286)
  output_tokens              17880 -> 19475  reported  NOISE
  words                      106 -> 63       reported  REAL (p=0.0286)
  commitments                2.814 -> 2.508  reported  REAL (p=0.0286)
```

Spread over the four repetitions:

| check | Sonnet min..max (median) |
|---|---|
| item_not_held | 0.012..0.047 (0.035) |
| third_person_protagonist | 0.000..0.023 (0.012) |
| take_denied | 0.000..0.056 (0.028) |
| pickup_invented | 0.000..0.000 (0.000) |
| unrecorded_arrival | 0.000..0.000 (0.000) |
| inscription_misquoted | 0 of 43 in every repetition |
| words | 62..65 (63) |
| commitments | 2.412..2.598 (2.508) |
| latency_median | 2.22..2.44 s (2.41) |
| latency_p95 | 4.76..5.59 s (4.91) |

## Read by hand

- **Closer to the records than Haiku.** It quotes the daybook and the index
  word for word, and on the wait cases it does not give Rowe moves he never
  made. The details that look invented mostly come from the world file: Rowe
  "fills the doorway" and carries an "Inspectorate seal on its chain" in
  `db/seeds/worlds/the-unrecorded-hour.yml`, and "no copy exists anywhere in
  the Registry" is from the index's own description.
- **Half the flagged `item_not_held` readings are on move cases** (5 of 11),
  which use the arrival call. That call stays on Mistral in play (see below).
  Of the rest, `take-apron-wearing` (3 of 4) is real: it keeps the index
  "still inside" an apron that the records have on the floor. `take-index-*` lift
  the index "from inside the folded apron", which is the before-state; the
  check reads the after-state, so this is partly a misfire.
- **`take_denied` is real**: on `take-anything-here` the stamp is "already in
  your hand". The same reading also calls the immovable filing press something
  that "could be carried off".
- **`third_person_protagonist` looks like a misfire**: all four flags are
  arrival readings where Rowe "says your name, Vance". That is dialogue
  addressed to the player, not the player written in the third person.

## Failures

All 19 failed rows over the four repetitions are on move cases, in the
schema'd arrival call. Sixteen are a field reaching its `maxLength`
(`description` 9, `summary` 3, both 4), and three are `JSON::ParserError`:
Sonnet answered in plain prose and ignored the schema. **In play the prose route
leaves the arrival call on Mistral**. The bench arm sends every call to the
hub, so the 12 move cases measure a call the route does not move. The other 78
cases are exactly the calls it does.

## Cost

No dollars: this runs on subscription quota through the hub. 360 calls, 77,852
output tokens, some of them low-effort thinking. **Input tokens are not
measured on this arm**, for the reason given in the Haiku set's README.
