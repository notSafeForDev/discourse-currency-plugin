# frozen_string_literal: true

class CreateEconomyEarnings < ActiveRecord::Migration[7.2]
  def change
    create_table :economy_earnings do |t|
      t.integer :user_id, null: false
      t.date :date, null: false
      t.integer :amount, null: false
    end

    add_index :economy_earnings, %i[user_id date], unique: true
    add_index :economy_earnings, :date
  end
end
