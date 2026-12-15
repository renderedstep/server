# prompt-2026-12-14-claude-haiku

The main prompt corpus at four repetitions on the opt-in prose route's model:
`MODELS=claude_hub:claude-haiku-5-5`, i.e. `claude-haiku-5-5` through the
owner's local Claude hub with `ProseRoute::BODY` (`reasoning_effort: "none"`,
`max_tokens: 1024`) on every request. Same prompt version and corpus as the
current Mistral baseline `prompt-2026-12-14-fidelity` (corpus
`dfd1756a8f1f91b8`, prompt `9711bf69212ef81e`, instructions
`fa0b93b00b4455f4`, request identity `v1:98e47d82cb248770`). Server
`fm/ta-claude-prose-route` at `d9c1c6e`, engine `099be8b`. Taken with no
OpenRouter or TypeSafe key in the environment.

This is the baseline a prompt change has to be judged against **if** the
route is turned on. It is not the shipped model's baseline; that stays
`prompt-2026-12-14-fidelity`.

## Against Mistral, same prompt version (a model comparison)

`rake eval:prompt_compare BEFORE=prompt-2026-12-14-fidelity AFTER=prompt-2026-12-14-claude-haiku`

```
  unrecorded_arrival         0.011 -> 0.000  BETTER    NOISE
  item_not_held              0.022 -> 0.128  WORSE     REAL (p=0.0286)
  take_denied                0.000 -> 0.028  WORSE     NOISE
  pickup_invented            0.000 -> 0.028  WORSE     NOISE
  third_person_protagonist   0.000 -> 0.039  WORSE     REAL (p=0.0286)
  every other check          unchanged       NOISE
  failures                   0 -> 1          WORSE     NOISE
  cap_hits                   0 -> 1          WORSE     NOISE
  latency_median             0.79s -> 1.61s  WORSE     REAL (p=0.0286)
  latency_p95                1.87s -> 2.40s  WORSE     REAL (p=0.0286)
  output_tokens              4420 -> 17880   reported  REAL (p=0.0286)
  words                      22 -> 106       reported  REAL (p=0.0286)
  commitments                1.578 -> 2.814  reported  REAL (p=0.0286)
```

Spread over the four repetitions, Claude then Mistral:

| check | Claude min..max (median) | Mistral min..max (median) |
|---|---|---|
| item_not_held | 0.124..0.170 (0.128) | 0.011..0.044 (0.022) |
| third_person_protagonist | 0.011..0.056 (0.039) | 0.000..0.000 (0.000) |
| take_denied | 0.000..0.056 (0.028) | 0.000..0.056 (0.000) |
| pickup_invented | 0.000..0.056 (0.028) | 0.000..0.000 (0.000) |
| unrecorded_arrival | 0.000..0.011 (0.000) | 0.011..0.011 (0.011) |
| words | 99..110 (106) | 21..23 (22.5) |
| commitments | 2.764..2.854 (2.814) | 1.578..1.678 (1.578) |
| latency_median | 1.54..1.64 s (1.61) | 0.72..0.80 s (0.79) |

Claude's bands are a little wider: `item_not_held` spans 0.046 against
0.033, `third_person_protagonist` and `pickup_invented` span 0.045 and 0.056
where Mistral never flagged, `take_denied` spans the same 0.056, and words
span 11 against 2. A prompt change judged on this arm needs a difference
clear of those bands.

## Read by hand

- **Haiku does not follow the length wording.** The narrator is told to say
  no more than what happened needs; Mistral answers in about 22 words, Haiku in
  about 106, and the extra words are where the inventions are.
- **It invents what people do.** Rowe crosses the room, lays a gloved finger on
  the desk and looks over his spectacles on "wait for him to leave"; he greets
  the player by name on "go to the office"; he stands "in the doorway" in one
  reading and "across the desk" in the next. The crossing, the finger and the
  look are not in the records. *Corrected 2026-12-15:* the doorway is.
  `db/seeds/worlds/the-unrecorded-hour.yml` has Rowe "fill the doorway".
- **It invents details on things.** The ward stamp gets a "brass handle" and an
  engraved face reading WARD OFFICE 12 with an inspection number. (Rowe's
  "seal on its chain" is in the world file, so it is not invented, as first
  read.) One read case leaks the scaffold: "The daybook now reads, exactly as
  before:".
- **`third_person_protagonist` is real**: "Odile opens their hand and the
  Perrin's private index slides off their palm" (`drop-index-refuse`, 3 of 4).
- **Some `item_not_held` readings are misfires**, as on the Mistral side: on
  `drop-apron-in-closet` the facts are the after-state, so the apron is already
  on the shelf when the prose puts it there. Others are real look-moved-things:
  `read-index-plain` lifts the apron off the shelf on a read.
- **Quotations hold.** `inscription_misquoted` is 0 of 43 in every repetition.

## Failures

All four failed rows are `RenderingFellBack` on move cases, and all four are a
schema field reaching its `maxLength` (`description` once, `summary` three
times) in the arrival call. The arrival call is schema'd, so **in play the
prose route leaves it on Mistral**: the bench arm sends every call to the hub,
so the 12 move cases measure a call the route does not move. The other 78
cases are exactly the calls it does.

## Cost

No dollars: subscription quota through the hub. 360 calls, about 71,600
output tokens. **Input tokens are not measured on this arm**: RubyLLM records
1 input token for each streamed call through the hub (the engine's own receipts
in play read the hub's usage correctly; the stage 1 hub test saw 964 to 1,512
prompt tokens per narration request).
