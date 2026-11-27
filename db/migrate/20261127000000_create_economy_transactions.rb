# frozen_string_literal: true

class CreateEconomyTransactions < ActiveRecord::Migration[7.2]
  def change
    create_table :economy_transactions do |t|
      t.integer :user_id, null: false
      t.integer :amount, null: false
      t.string :description, null: false
      t.datetime :created_at, null: false
    end

    add_index :economy_transactions, :user_id
  end
end
