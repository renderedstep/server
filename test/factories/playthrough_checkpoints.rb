FactoryBot.define do
  # ONE GAME AS IT STOOD AFTER A TURN, in the room the game stands in. The
  # payload is the shape `Playthrough::Checkpoint.take!` writes, empty: a test
  # that needs the rows a game really held takes one with `.take!`. A turn
  # that moved nobody by default; `:arrival` for one that walked in.
  factory :playthrough_checkpoint, class: "Playthrough::Checkpoint" do
    association :playthrough, :started
    location { playthrough.current_location }
    payload do
      { "version" => Playthrough::Checkpoint::VERSION,
        "playthrough" => { "current_location_id" => location.id, "current_scene_id" => nil, "ended_at" => nil },
        "rows" => {}, "marks" => {}, "progress" => {} }
    end

    trait :arrival do
      arrival { true }
    end
  end
end
