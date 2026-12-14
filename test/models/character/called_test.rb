require "test_helper"

class Character::CalledTest < ActiveSupport::TestCase
  # THE COLUMN AS THE ENGINE READS IT (`turn::person_of`): the strings of a
  # JSON array, none blank, and anything else no name at all.
  test "loads the names of a JSON list and nothing else" do
    assert_equal %w[mother ma], Character::Called.load('["mother","ma"]')
    assert_equal %w[mother], Character::Called.load('["mother", 3, "", " ", null]')
    [ nil, "", "null", "[]", '"mother"', '{"mother":true}', "mother", "[mother" ].each do |stored|
      assert_equal [], Character::Called.load(stored), stored.inspect
    end
  end

  test "no names is a null, and names are a JSON list" do
    assert_nil Character::Called.dump([])
    assert_nil Character::Called.dump(nil)
    assert_equal '["mother"]', Character::Called.dump([ "mother" ])
  end

  # The engine's `room::without_determiners`, case for case.
  test "takes a possessive or a determiner off the front of a name, as long as something is left" do
    {
      "your mother" => "mother", "my mother" => "mother", "her mother" => "mother", "Your Mother" => "Mother",
      "Ida's mother" => "mother", "Ida’s mother" => "mother", "woman's son" => "son",
      # Only determiners and possessives come off: "old" is a word of the name.
      "the old woman's son" => "old woman's son",
      "the guard" => "guard", "  your   mother " => "mother", "mother" => "mother", "your" => "your",
      "'s mother" => "'s mother", "Annis Marsh" => "Annis Marsh", "" => ""
    }.each do |typed, bare|
      assert_equal bare, Character::Called.without_determiners(typed), typed.inspect
    end
  end

  test "a person's names are the fullname, the nickname and what they are called, in that order" do
    annis = build(:character, fullname: "Annis Marsh", nickname: "Annis", called: %w[mother ma])

    assert_equal [ "Annis Marsh", "Annis", "mother", "ma" ], annis.names
    assert_equal [ "Tobin Reed" ], build(:character, fullname: "Tobin Reed", nickname: "", called: []).names
  end

  # The record holds what the engine would read: a blank or a number is no
  # name, so it is gone as soon as it is assigned.
  test "a person keeps only the names of what they are called" do
    assert_equal %w[mother], build(:character, called: [ "mother", "", " ", 3 ]).called
    assert_equal [], build(:character, called: nil).called
  end

  test "a row written with no names reads as none and is stored as null" do
    person = create(:character, called: [])

    assert_equal [], person.reload.called
    assert_nil Character.connection.select_value(Character.where(id: person.id).select(:called).to_sql)
  end

  # A value written by hand that the engine reads as nothing reads as nothing
  # here too, rather than raising on the first read.
  test "a malformed row reads as no names" do
    person = create(:character)
    Character.where(id: person.id).update_all("called = 'mother'")

    assert_equal [], person.reload.called
  end
end
