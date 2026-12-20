FactoryBot.define do
  factory :floor_shape, class: "Location::FloorShape" do
    initialize_with do
      new("x" => 0, "y" => 0, "z" => 0, "width" => 8, "depth" => 8,
          "floor_shape" => { "version" => 1, "type" => "orthogonal_polygon",
                             "vertices" => [ [ 0, 0 ], [ 8, 0 ], [ 8, 3 ], [ 4, 3 ], [ 4, 8 ], [ 0, 8 ] ] })
    end
  end
end
