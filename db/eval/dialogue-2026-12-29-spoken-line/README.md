# dialogue-2026-12-29-spoken-line

The dialogue study's main corpus (9 cases), bought again at four repetitions after the character's answer gained an
optional `spoken_line` (the words said aloud, kept on the interaction under the
character who said them) and the exchange narrator was told to keep those words
inside quotation marks. Every call was answered by
`mistralai/mistral-medium-3-5`, the arm `Eval::Dialogue::Budget` pins. It
replaces `dialogue-2026-12-14-fidelity` as the corpus's baseline in `Eval::Dialogue`, which
stays as history.

`rake eval:dialogue_compare BEFORE=dialogue-2026-12-14-fidelity AFTER=dialogue-2026-12-29-spoken-line`:
`state_failure` 0 -> 0, `exchange_failure` 0 -> 0, reaction words and narration
words all read noise.

The change itself: in all 36 exchanges the character filled `spoken_line`
with the words of the quoted speech in its `action`, and the narration kept
those words in all 36.

Cost: 72 calls, the ledger's conservative accounting $0.2432; the provider
charged $0.0888 for the character calls. The ledger is in `dialogue.json` under
`budget`.
