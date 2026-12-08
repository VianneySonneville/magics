class AddFrenchToCards < ActiveRecord::Migration[8.1]
  def change
    add_column :cards, :name_fr, :string
    add_column :cards, :type_line_fr, :string
    add_column :cards, :oracle_text_fr, :text
    add_column :cards, :image_fr_normal, :string
    add_column :cards, :image_fr_back, :string
    add_column :cards, :fr_checked_at, :datetime
  end
end
