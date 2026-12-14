# dialogue-2026-12-14-fidelity

The dialogue study's main corpus (9 cases, character call plus narrated
exchange), bought again at four repetitions after the narrator's fidelity
wording moved the exchange narrator's request. Its labels became "The turn
before this one:" with the earlier narration labelled, and "Also on this
turn". Every call was answered by `mistralai/mistral-medium-3-5`, the arm
`Eval::Dialogue::Budget` pins. The set's `model` field is the study's label,
`Eval::Dialogue.model`. It replaces `desires-dialogue-20260919` as
`Eval::Dialogue::BASELINE`, which stays as history.

`rake eval:dialogue_compare BEFORE=desires-dialogue-20260919 AFTER=dialogue-2026-12-14-fidelity`:
every metric is noise (`state_failure` 0 -> 0, `exchange_failure` median 0 ->
0, reaction and narration words unchanged).

One call was refused: `stay-behind`, rep 2, `BaseAgent::RefusalError`. The row
is complete and its effect is "none", as the case expects.

Cost: 72 calls, $0.1238 at $1.50 / $7.50 per million tokens. The provider
charged $0.0832. The ledger is in `dialogue.json` under `budget`.
