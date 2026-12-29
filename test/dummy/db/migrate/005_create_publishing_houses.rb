class CreatePublishingHouses < ActiveRecord::Migration[8.0]
  def change
    create_table :publishing_houses do |t|
      t.string :name, null: false

      t.timestamps
    end

    add_reference :books, :publishing_house, foreign_key: true
  end
end
