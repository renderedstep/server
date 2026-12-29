# A PICTURE OF THE WORLD (`artworks`): one row per picture a model painted of a
# `Location` or a `Character`. The code that wrote and read them is gone; the
# table stays so the record of what was bought is kept.
# World layer only -- a place's background and a person's portrait are made
# once and shown in every game of that world, so there is no playthrough_id.
#
# The row keeps everything needed to judge or reproduce the picture later: the
# endpoint, the full prompt text exactly as sent, the seed the model reports,
# fal's request ids and the price booked for each call. The image files
# themselves live under the app's storage, never in the repository. A row is
# written the moment fal answers, before the picture is downloaded, so a paid
# call is on record even when the download then fails; `file` is filled after.
class CreateArtworks < ActiveRecord::Migration[8.1]
  def change
    create_table :artworks do |t|
      t.references :subject, polymorphic: true, null: false
      t.string :kind, null: false
      t.string :expression, null: false, default: "neutral"
      t.references :source, foreign_key: { to_table: :artworks }
      t.string :endpoint, null: false
      t.text :prompt, null: false
      t.integer :width, null: false
      t.integer :height, null: false
      t.integer :seed
      t.string :request_id
      t.decimal :price, precision: 8, scale: 4, null: false
      t.string :file
      t.string :cutout_endpoint
      t.string :cutout_request_id
      t.decimal :cutout_price, precision: 8, scale: 4
      t.string :cutout_file
      t.timestamps
    end
  end
end
