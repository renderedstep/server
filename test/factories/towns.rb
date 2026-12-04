FactoryBot.define do
  # A town of three streets and a square that nobody has laid out yet: the
  # place is a stub with no footprint, which is what a world file's `town:`
  # loads as. Nothing here rolls; ask for another shape by passing it.
  factory :town do
    location { association :location, :stub }
    streets { 3 }
    square { true }
  end
end
