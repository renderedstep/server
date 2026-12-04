require "test_helper"

class Renpy::TextTest < ActiveSupport::TestCase
  test "a bracket, a brace, a quote and a backslash are written so Ren'Py shows them" do
    assert_equal '[[name] {{b} \\"hi\\" a\\\\b', Renpy::Text.say('[name] {b} "hi" a\\b')
  end

  test "a line of the script is one line" do
    assert_equal "one two three", Renpy::Text.say("one\n two\r\n\tthree ")
    assert_equal "A title with a break", Renpy::Text.comment("A title\nwith a break")
  end

  test "a paragraph is cut after each sentence, keeping closing quotes on it" do
    assert_equal [ "He does not say anything.", "Neither do you." ],
                 Renpy::Text.sentences("He does not say anything. Neither do you.")
    assert_equal [ %("Rent," he says.), %("Now."), "You stare." ],
                 Renpy::Text.sentences(%("Rent," he says. "Now." You stare.))
    assert_equal [ "Who is there?", "Nobody!", "Wait…", "Gone." ],
                 Renpy::Text.sentences("Who is there? Nobody! Wait… Gone.")
  end

  test "a sentence is not cut before a lower-case word, and a blank line always ends one" do
    assert_equal [ %("Why?" she asks.) ], Renpy::Text.sentences(%("Why?" she asks.))
    assert_equal [ "First part", "second part." ], Renpy::Text.sentences("First part\n\nsecond part.")
  end

  test "no word is dropped" do
    paragraph = %(One. "Two," said three. Four? (Five.) Six!\n\nSeven.)

    assert_equal paragraph.squish, Renpy::Text.sentences(paragraph).join(" ")
  end
end
