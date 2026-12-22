FactoryBot.define do
  # The first strip of a town's plan: a square 20 paces a side at the town's
  # origin. Nothing here rolls; ask for another strip by passing it.
  factory :town_strip do
    town
    position { 0 }
    kind { Town::SQUARE }
    x { 0 }
    y { 0 }
    width { 20 }
    depth { 20 }
  end
end
