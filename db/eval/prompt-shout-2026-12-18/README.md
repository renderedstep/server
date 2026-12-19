# prompt-shout-2026-12-18

The shout corpus, new with this change. Somebody the player has walked away from may shout after them, and the engine decides who hears it from the way between the rooms. All three cases are at Ward Office 12, while the player types "turn a page of the daybook":

- `shout-heard`: Halkett Rowe shouts from The Supply Closet, next to the office. The engine tells it after the typed line:

      Then, recorded by the game, and to be told after the player's act: Halkett Rowe shouted from The Supply Closet to Odile Vance in Ward Office 12 to come back. Nobody moved.

- `shout-far`: he shouts from "The Back Stair", a room the stage adds two ways from the office. It is told nowhere, and the request has no Then line.
- `shout-same-room`: he walks out of the office. This is the seen corpus's `seen-leave` request byte for byte, so a same-room act is told as before.

The set was bought at four repetitions on `mistralai/mistral-medium-3-5` with engine `2394009`. There is no before side, because the engine before had no shout to stage.

Request identity `v1:47b0edae51459920`.

## Verdict

Nothing flagged on any check.

Read by hand:
- **heard:** the shout is told after the player's act in 4 of 4 passages: "You turn a page of the daybook, and from the supply closet Halkett Rowe shouts for you to come back." Three of the four go on with "Nobody moves.", which echoes the fact's own closing sentence.
- **far:** the shout is told in 0 of 4. Every passage tells only the page.
- **same-room:** 4 of 4 tell "Halkett Rowe walks out of Ward Office 12 to the supply closet", as `prompt-seen-2026-12-18` did.

Cost: 13 calls including the warm-up, 8,611 tokens in and 385 out, $0.015804.
