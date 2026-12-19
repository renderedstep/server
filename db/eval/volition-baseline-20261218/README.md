# Typed volition decision with a shout on offer: 12 staged rooms x 4 repetitions

`rake eval:volition_baseline CAP=0.01 SET=volition-baseline-20261218` sent each of the twelve staged rooms in `requests.json` four times. It went to OpenRouter Decisions (`typesafe/jev-1.13`, on `OPENROUTER_API_KEY`) under a 0.01 USD ceiling that stops rather than exceeds. All 48 calls answered 200.

It is bought again because the requests moved. The act question now offers a shout to whoever the player has just walked away from. In two of the twelve rooms the player stands in the next room:

    hallway-grenn-alone  act_5: "Shout to Isbet Marrow in Grenn's Boarding House, Room 3 to come back."
    tidepost-neb-alone   act_3: "Shout to Coraith Vell in The Causeway Court to come back."

Nothing else in any request moved, and the other ten rooms are byte for byte what `volition-baseline-20260926` sent. That set is kept as it was measured.

`rake eval:volition_baseline_summary SET=volition-baseline-20261218` prints the full per-room summary for free. `Eval::VolitionBaselineTest` pins the headline figures below.

## Cost

48 calls, 0.00169512 USD by the receipts' `usage.cost`, 0.000035315 per call. The credit delta reads 0, because the account is shared.

## What it shows, against `volition-baseline-20260926`

- **Nobody shouted.** Grenn Ollivar in the hallway walks into Room 3 after the player on 4 of 4, as before. Neb Halloran at the Tide Post stays put on 4 of 4, as before.
- **One person's split moved by one repetition**: Perrin Lasco in Ward Office 12 gave the player his private index on 3 of 4 and stayed put on 1 (before: 2 and 2). His room offers no shout, and that split was already 2 and 2, so this is the split's own noise. The shapes are 37 waits, 8 walks out, 8 pick-ups and 3 gives, out of 56 answers (before: 38 and 2).
- **Serves did not move**: every person's serves answer is the one they gave before.
- **Pressure**: mean 0.627, range 0.44 to 0.85, at or over 0.5 in 47 of 56 answers (before 48). Ammon Brace alone in the Causeway Court scored 0.49 on one repetition, against a mean of 0.505.
