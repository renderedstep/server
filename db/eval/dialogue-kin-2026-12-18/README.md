# dialogue-kin-2026-12-18

The kin corpus, new with this change. Cal asks Maren what is for breakfast,
twice: once where Cal calls her "mother" (`characters.called`), and once where
nobody is called anything. When the player calls the person they are talking
to something, the exchange narrator is now told to name her that way ("your
mother", "Your mother" at the start of a sentence). Every call was answered by
`mistralai/mistral-medium-3-5`, with engine `98bb0d9`.

The before side was bought the same day on engine `2aa4892` and is not kept.
`rake eval:dialogue_compare` against it:
- `state_failure` and `exchange_failure` 0 -> 0;
- reaction words 64 -> 66 and narration words 50 -> 47, both noise.

Read by hand:
- With "mother": before, "Maren pauses..." in 4 of 4. After, "Your mother
  pauses / wipes her hands..." in 4 of 4.
- With nobody called: "Maren" on both sides, 8 of 8.

Cost: 16 calls, $0.0308 at $1.50 / $7.50 per million tokens. The provider
charged $0.0189 for the character calls and reported no charge for the
narration calls.
