FactoryBot.define do
  # A PICTURE OF A PLACE, as `rake art:generate` keeps one. The file name is
  # fixed text, never a roll; a test that needs the file on disk writes it
  # under `Artwork.root` itself, because a row without its file is not shown.
  factory :artwork do
    association :subject, factory: :location
    kind { "background" }
    expression { Artwork::NEUTRAL }
    endpoint { FalImageAgent::TEXT_TO_IMAGE }
    prompt { "A painted background for a visual novel." }
    width { 1920 }
    height { 1080 }
    seed { 4242 }
    request_id { "req-background" }
    price { FalImageAgent::PRICES.fetch(FalImageAgent::TEXT_TO_IMAGE) }
    file { "location/req-background.png" }

    # A PERSON STANDING, knees up, with the cut-out a scene shows.
    trait :standing do
      association :subject, factory: :character
      kind { "standing" }
      prompt { "A character portrait for a visual novel." }
      width { 1024 }
      height { 1536 }
      request_id { "req-standing" }
      file { "character/req-standing.png" }
      cutout_endpoint { FalImageAgent::REMOVE_BACKGROUND }
      cutout_request_id { "req-standing-cut" }
      cutout_price { FalImageAgent::PRICES.fetch(FalImageAgent::REMOVE_BACKGROUND) }
      cutout_file { "character/req-standing-cut.png" }
    end

    # THE PROTAGONIST'S HEAD AND SHOULDERS, beside the text box.
    trait :side do
      standing
      kind { "side" }
      width { 1024 }
      height { 1024 }
      request_id { "req-side" }
      file { "character/req-side.png" }
      cutout_request_id { "req-side-cut" }
      cutout_file { "character/req-side-cut.png" }
    end
  end
end
