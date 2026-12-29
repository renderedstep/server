# dialogue-kin-2026-12-29-spoken-line

The kin corpus, bought again at four repetitions after the character's answer gained an
optional `spoken_line` (the words said aloud, kept on the interaction under the
character who said them) and the exchange narrator was told to keep those words
inside quotation marks. Every call was answered by
`mistralai/mistral-medium-3-5`, the arm `Eval::Dialogue::Budget` pins. It
replaces `dialogue-kin-2026-12-18` as the corpus's baseline in `Eval::Dialogue`, which
stays as history.

`rake eval:dialogue_compare BEFORE=dialogue-kin-2026-12-18 AFTER=dialogue-kin-2026-12-29-spoken-line`:
`state_failure` and `exchange_failure` 0 -> 0 read noise. Reaction words 66 -> 62
read inconclusive; narration words 46.5 -> 32.5 read REAL, a shorter narration
of the same exchange (a length, not a check).

The change itself: in all 8 exchanges the character filled `spoken_line`
with the words of the quoted speech in its `action`, and the narration kept
those words in all 8.

Cost: 16 calls, the ledger's conservative accounting $0.0568; the provider
charged $0.0204 for the character calls. The ledger is in `dialogue.json` under
`budget`.
