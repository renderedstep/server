FactoryBot.define do
  # A house plot standing north of the town's first strip -- the factory's
  # square at the origin, which it touches along y = 20 when the plot is laid
  # south of it -- so by default it stands south of that square, its door
  # on its north wall. Nothing here rolls; ask for another plot by passing it.
  factory :plot do
    town
    position { 0 }
    strip { 0 }
    side { Location::Box::SOUTH }
    x { 4 }
    y { 20 }
    width { 8 }
    depth { 7 }
    door_x { 7 }
    door_y { 20 }
    kind { "house" }
  end
end
