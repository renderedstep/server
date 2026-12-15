# prompt-look-2026-12-15

The look corpus, new with this change. It has three cases: a look around with
one person present, a look around with two, and a look at a person. On a look
the engine now tells the narrator how each person here looks, in the world's
words ("How each of them looks:"). The turn also gets its own line asking for
the people along with the room. Bought at four repetitions on
`mistralai/mistral-medium-3-5` with engine `cf0e0ed`. The before side,
`prompt-look-2026-12-15-before`, was bought the same day on the same model
with engine `099be8b`.

Request identity `v1:ec893338125acbfa` -> `v1:242b921f86b40fee`. No other
corpus's request identity moved: none of them plays a look.

## Verdict

Every check reads unchanged NOISE, with nothing flagged on either side. The
REAL figures are reported ones that come with the people being described:
output tokens 172 -> 240, words 38 -> 60, and median latency 0.99s -> 1.32s.

Read by hand:
- One person (Ward Office 12): before, Rowe is named in 1 of 4 passages. After,
  he is in 4 of 4, in his appearance's words ("grey coat immaculate, seal
  glinting on its chain").
- Two people (the Tide Post): before, Justicar Brace is dropped 4 of 4. After,
  both are told 4 of 4, Neb "broad and sunburnt" and Brace "neat and dry in
  his gown, his hands folded against the cold".
- A look at a person: before, the narrator made Rowe up ("his grey coat is
  dry", "shifts his weight"). After, he is "tall, unhurried, immaculate", from
  the world. Two of four also describe the room, as the line asks.

Cost: 12 calls, $0.0245 (before $0.0156). The warm-up call records no tokens.
