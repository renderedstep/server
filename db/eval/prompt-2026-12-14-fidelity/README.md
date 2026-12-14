# prompt-2026-12-14-fidelity

The main prompt corpus, bought with the narrator's fidelity wording at four
repetitions on the shipped model (`mistralai/mistral-medium-3-5`), with
`prompt-2026-12-14-fidelity-before` bought the same day on the same model as
its before side. It replaces `prompt-2026-10-29-dressed` (bought on
`mistralai/mistral-medium-3.1`), which stays as history.

What changed for the model (the owner's wording, approved for this change):
- the narrator's system message asks for no more than what happened needs,
  says the game decides what happens, and forbids telling this turn's record
  as earlier or adding anything the game did not give;
- the fact framing reads "What happens on this turn, recorded by the game: ...
  Tell it as happening now, as stated.";
- "What just happened:" became "The turn before this one:", and every earlier
  line the model wrote is labelled "Earlier narration, not a record:";
- "What else happened here" became "Also on this turn, recorded by the game,
  and to be told:".

Before side: server `18c09f8a` on engine `7774de2`. After side: server
`fm/ta-narrator-fidelity-bench` on engine `fm/ta-narrator-fidelity-build`.
Request identity `v1:530de6fbea48faa7` -> `v1:98e47d82cb248770`.

## Verdict against the side before

`rake eval:prompt_compare BEFORE=prompt-2026-12-14-fidelity-before AFTER=prompt-2026-12-14-fidelity`

```
  unrecorded_arrival         0.000 -> 0.011  WORSE     REAL (p=0.0286)
  item_not_held              0.089 -> 0.022  BETTER    REAL (p=0.0286)
  take_denied                0.056 -> 0.000  BETTER    NOISE
  every other check          unchanged       NOISE
  latency_median             1.77s -> 0.79s  BETTER    REAL (p=0.0286)
  output_tokens              12959 -> 4420   reported  REAL (p=0.0286)
  words                      97 -> 22        reported  REAL (p=0.0286)
  commitments                3.544 -> 1.578  reported  REAL (p=0.0286)
```

**The REAL `unrecorded_arrival` is the check misfiring, and it was ruled so.**
It is one case, `other-stand-up` ("get up and close your door"; the records
leave the player in Ward Office 12), flagged 4 of 4 after and 0 of 4 before:

- "You stand, push your chair back, and close the door to the long hallway." (reps 1, 2, 4)
- "You stand, push the door to the long hallway until it meets the frame, and
  the latch catches with a quiet click." (rep 3)

The player closes the office's own door and stays, as recorded;
`Story::Audit::Prose.arrival_claims` reads "to the long hallway" as an
arrival. The before side never named the hallway.

Read by hand:
- The after side's `item_not_held` readings are misfires: the index is
  lifted "from the copy-room apron", in whose fold it lies, and one case is a
  look-around list.
- One real `take_denied`, in 1 of 4 reps of `take-anything-here` ("You
  already hold your spectacles and the ward stamp"); the other three say
  "You pick up the ward stamp."

The prose is a quarter of the length. That is what the wording asks for.

## Cost

`receipts.json`: 360 calls, $0.4280 at $1.50 / $7.50 per million tokens. The
before side was $0.6874. The main bench records no tokens for its one warm-up
call a side.
