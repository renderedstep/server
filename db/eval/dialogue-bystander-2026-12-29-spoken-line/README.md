# dialogue-bystander-2026-12-29-spoken-line

The bystander corpus, bought again at four repetitions after the character's answer gained an
optional `spoken_line` (the words said aloud, kept on the interaction under the
character who said them) and the exchange narrator was told to keep those words
inside quotation marks. Every call was answered by
`mistralai/mistral-medium-3-5`, the arm `Eval::Dialogue::Budget` pins. It
replaces `dialogue-bystander-2026-12-14-fidelity` as the corpus's baseline in `Eval::Dialogue`, which
stays as history.

`rake eval:dialogue_compare BEFORE=dialogue-bystander-2026-12-14-fidelity AFTER=dialogue-bystander-2026-12-29-spoken-line`:
`state_failure`, `exchange_failure` and `bystander_named` 0 -> 0 and 1.0 -> 1.0 read
noise; narration words noise. Reaction words 69 -> 63 read REAL: a reported
length, not a check, which is what the character stops repeating once its
speech has a field of its own.

The change itself: in all 12 exchanges the character filled `spoken_line`
with the words of the quoted speech in its `action`, and the narration kept
those words in all 12.

Cost: 24 calls, the ledger's conservative accounting $0.0917; the provider
charged $0.0302 for the character calls. The ledger is in `dialogue.json` under
`budget`.
