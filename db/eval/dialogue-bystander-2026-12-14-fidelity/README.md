# dialogue-bystander-2026-12-14-fidelity

The bystander corpus (an exchange while Tobin, standing by, spoke up unasked),
bought again at four repetitions after the narrator's fidelity wording. The
exchange narrator now reads "Also on this turn, recorded by the game, and to
be told: ..." and is asked to narrate what Tobin said 'as "Also on this turn"
above records.' Every call was answered by `mistralai/mistral-medium-3-5`. It
replaces `dialogue-bystander-2026-10-02` as `Eval::Dialogue::BYSTANDER_BASELINE`,
which stays as history.

`rake eval:dialogue_compare BEFORE=dialogue-bystander-2026-10-02 AFTER=dialogue-bystander-2026-12-14-fidelity`:
- `bystander_named` 1.0 -> 1.0: Tobin was named in every exchange;
- `state_failure` and `exchange_failure` 0 -> 0;
- reaction words 63 -> 69 reads REAL. That is a reported length of the
  character's answer, not a check, and the model also changed.

Cost: 24 calls, $0.0444 at $1.50 / $7.50 per million tokens. The provider
charged $0.0286.
