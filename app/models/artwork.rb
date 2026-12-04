# A PICTURE OF THE WORLD, painted once and kept: a place's background or a
# person's portrait, for the Ren'Py export (`Renpy::Export`).
#
# PICTURES BELONG TO THE WORLD, NOT TO A PLAYTHROUGH. This is the persistence
# model applied to art (AGENTS.md): a background is made once per `Location`
# and a portrait once per `Character`, and every later scene in that room, in
# every game of that world, shows the same file without paying again. That is
# also how a person keeps one face across scenes -- it is literally the same
# picture. So there is no playthrough_id here.
#
# THE KINDS:
#
#   background  a `Location`, empty, 1920x1080, the scene's backdrop
#   standing    a `Character` on stage, knees up, 1024x1536, cut out
#   side        the protagonist's head and shoulders beside the text box,
#               1024x1024, cut out
#
# A standing person may also have a second `expression` (`EXPRESSIONS`), made
# by Seedream's edit endpoint from their neutral portrait (`source`).
#
# A ROW IS EVERYTHING NEEDED TO JUDGE OR REPRODUCE ITS PICTURE: the endpoint,
# the full prompt exactly as sent (`Artwork::Prompt`), the seed the model
# reported, fal's request ids and the list price booked for each call. A retake
# is a new row; the newest row of a kind is the one shown, and the older ones
# stay so two takes can be compared side by side.
#
# THE FILES ARE NOT IN THE REPOSITORY. They live under `Artwork.root`
# (`TA_ART_ROOT`, else storage/art, which .gitignore keeps out), on the
# machine that ran `rake art:generate`; `file` and `cutout_file` are relative
# to it. Only that task writes a row (`Artwork::Painter`), and only it spends;
# it writes the row as soon as fal answers, so `file` is blank on a row whose
# download failed -- a paid call is on record either way.
class Artwork < ApplicationRecord
  KINDS = %w[background standing side].freeze

  # The fixed list a second expression is picked from. Choosing one from game
  # state is later work; this list is what `rake art:prompts` offers.
  NEUTRAL = "neutral".freeze
  EXPRESSIONS = [ NEUTRAL, "stern" ].freeze

  belongs_to :subject, polymorphic: true
  belongs_to :source, class_name: "Artwork", optional: true
  has_many :derived, class_name: "Artwork", foreign_key: :source_id, inverse_of: :source, dependent: :nullify

  validates :kind, inclusion: { in: KINDS }
  validates :expression, inclusion: { in: EXPRESSIONS }
  validates :endpoint, :prompt, presence: true
  validates :width, :height, numericality: { only_integer: true, greater_than: 0 }
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  validate :subject_suits_kind

  # Where the picture files are kept on this machine.
  def self.root = Pathname(Rails.configuration.x.art_root)

  # The picture shown for `subject` as `kind` in `expression`: the newest take
  # whose file is on this machine. A row whose download failed, or whose file
  # was made on another machine, is skipped -- it is a record of a call, not a
  # picture anybody can show.
  def self.current(subject, kind, expression = NEUTRAL)
    where(subject: subject, kind: kind, expression: expression).where.not(file: nil)
      .order(id: :desc).find { |artwork| artwork.shown_path }
  end

  def path = (self.class.root.join(file) if file.present?)

  def cutout_path = (self.class.root.join(cutout_file) if cutout_file.present?)

  # The file a scene shows: the cut-out when there is one, else the picture.
  # Nil when neither is on this machine's disk.
  def shown_path = [ cutout_path, path ].compact.find(&:file?)

  # What this row's calls were booked at.
  def total_price = price + (cutout_price || 0)

  private

  def subject_suits_kind
    wanted = kind == "background" ? "Location" : "Character"
    errors.add(:subject, "must be a #{wanted} for a #{kind} picture") unless subject_type == wanted
    errors.add(:expression, "is only for a standing portrait") if expression != NEUTRAL && kind != "standing"
  end
end
