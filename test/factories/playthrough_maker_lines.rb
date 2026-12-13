FactoryBot.define do
  # A line to the Maker, typed in a game nobody was invited to. See
  # Playthrough::MakerLine.
  #
  # PENDING BY DEFAULT, as a line is between being typed and being answered,
  # and a direction. One trait per reply kind, each with the words and quote
  # that kind needs, and one per other door.
  factory :playthrough_maker_line, class: "Playthrough::MakerLine" do
    playthrough { association :playthrough, :in_scene }
    scene { playthrough.current_scene }
    sequence(:request_token) { |n| "maker-line-#{n}" }
    text { "there should be a window over the stove" }

    trait :done do
      status { "answered" }
      reply_kind { "done" }
      reply_words { "The kitchen now has a window over the stove." }
      reply_quote { "A narrow window over the stove lets in the grey of the yard." }
      answered_at { Time.zone.parse("2026-12-13 12:00:00") }
    end

    trait :noted do
      status { "answered" }
      reply_kind { "noted" }
      reply_words { "the cook remembers the flood." }
      answered_at { Time.zone.parse("2026-12-13 12:00:00") }
    end

    trait :queued do
      status { "answered" }
      reply_kind { "queued" }
      reply_words { "a window that opens needs a rule for climbing through it." }
      answered_at { Time.zone.parse("2026-12-13 12:00:00") }
    end

    trait :clash do
      status { "answered" }
      reply_kind { "clash" }
      reply_words { "A window would let the cold in, which the kitchen is the refuge from." }
      reply_quote { "The kitchen has no window; it is the one warm room." }
      answered_at { Time.zone.parse("2026-12-13 12:00:00") }
    end

    trait :cannot do
      status { "answered" }
      reply_kind { "cannot" }
      reply_words { "a lamp in your hand is this game's, and only play gives you one." }
      answered_at { Time.zone.parse("2026-12-13 12:00:00") }
    end

    # A message from the chat panel, waiting.
    trait :chat do
      channel { "chat" }
      text { "what if the kitchen had somewhere to look out from?" }
    end

    # A chat message answered with talk, proposing one direction; for talk
    # with nothing proposed, ask for `reply_proposal: nil`.
    trait :talk do
      channel { "chat" }
      text { "what if the kitchen had somewhere to look out from?" }
      status { "answered" }
      reply_kind { "talk" }
      reply_words { "A window over the stove would give the cook the yard to watch." }
      reply_proposal { "There is a narrow window over the stove." }
      answered_at { Time.zone.parse("2026-12-13 12:00:00") }
    end

    # The sit-down switch, sat down; `text { "stand_up" }` for the other move.
    trait :session do
      channel { "session" }
      status { "posted" }
      text { "sit_down" }
    end
  end
end
