# Lista de deseos (PRD-F4 §5, US-0408): lo que se quiere comprar, con coste,
# prioridad, tienda, enlace, imagen (Active Storage) y estado. Un deseo puede
# convertirse en meta o hucha (goal_id, US-0409); si se borra la meta, el
# deseo queda sin enlazar.
class CreateWishlistItems < ActiveRecord::Migration[8.1]
  def change
    create_table :wishlist_items do |t|
      t.bigint :household_id, null: false
      t.string :name, null: false
      t.bigint :cost_cents
      t.string :currency, limit: 3, null: false
      t.string :priority, null: false, default: "want"
      t.bigint :category_id
      t.string :store
      t.string :url
      t.string :status, null: false, default: "wished"
      t.references :goal, foreign_key: { on_delete: :nullify }
      t.text :notes
      t.timestamps
    end

    add_index :wishlist_items, [ :household_id, :status ]
    add_index :wishlist_items, :category_id

    add_foreign_key :wishlist_items, :households
    # Categoría del mismo hogar (como movimientos y pagos recurrentes)
    add_foreign_key :wishlist_items, :categories, column: [ :category_id, :household_id ],
      primary_key: [ :id, :household_id ], on_delete: :restrict, name: "wishlist_items_category_household_fk"

    add_check_constraint :wishlist_items, "priority IN ('need', 'want', 'nice')", name: "wishlist_items_priority_check"
    add_check_constraint :wishlist_items, "status IN ('wished', 'purchased', 'discarded')", name: "wishlist_items_status_check"
    add_check_constraint :wishlist_items, "cost_cents IS NULL OR cost_cents > 0", name: "wishlist_items_coste_positivo"
    add_check_constraint :wishlist_items, "url IS NULL OR url ~* '^https?://'", name: "wishlist_items_url_http"
  end
end
