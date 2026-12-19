# Typed volition decision with the speech question and a shout on offer: 12 staged rooms x 4 repetitions

`rake eval:volition_baseline ROOMS=speech CAP=0.01 SET=volition-speech-baseline-20261218` sent each of the twelve staged rooms in `requests.json` four times. It went to OpenRouter Decisions (`typesafe/jev-1.13`, on `OPENROUTER_API_KEY`) under a 0.01 USD ceiling that stops rather than exceeds. All 48 calls answered 200.

It is bought again for the same reason as `volition-baseline-20261218`. The act question now offers a shout to whoever the player has just walked away from, in `hallway-grenn-alone` and `tidepost-neb-alone`. Those two rooms ask no speech question, because the player is not in them. Every other byte is what `volition-speech-baseline-20261004` sent. That set is kept as it was measured.

The transport differs from the set it replaces: OpenRouter Decisions here, TypeSafe direct there. The Jev release is the same.

`rake eval:volition_baseline_summary SET=volition-speech-baseline-20261218` prints the full per-room summary for free. `Eval::VolitionSpeechBaselineTest` pins the headline figures below.

## Cost

48 calls, 0.001865472 USD by the receipts' `usage.cost`, 0.000038864 per call. The credit delta reads 0, because the account is shared.

## What it shows, against `volition-speech-baseline-20261004`

- **Nobody shouted, and no act moved.** Every person chose the same acts on the same number of repetitions as before. The shapes are the same 38 waits, 8 walks out, 8 pick-ups and 2 gives, out of 56 answers.
- **Serves and words did not move.** Every person's serves answer and speech answer is the one they gave before: 36 "Say nothing." and 12 greetings, from the same three people.
- **Pressure**: mean 0.632, range 0.43 to 0.85, at or over 0.5 in 48 of 56 answers, as before. Every person's mean is within 0.01 of before except Neb Halloran alone at the Tide Post, one of the two rooms offering a shout. His mean is 0.025 higher (0.633, against 0.607), and he still stayed put on 4 of 4.
