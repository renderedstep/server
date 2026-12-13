FactoryBot.define do
  # A line to the Maker, typed in a game nobody was invited to. See
  # Playthrough::MakerLine.
  #
  # PENDING BY DEFAULT, as a line is between being typed and being answered.
  # One trait per reply kind, each with the words and quote that kind needs.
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
  end
end
