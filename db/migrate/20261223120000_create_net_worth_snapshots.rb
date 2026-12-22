# Snapshots del patrimonio (PRD-F5 §5, US-0508): uno por hogar y día, en la
# moneda base de ese momento, con una línea por cuenta, posición y bien. Los
# registrados solo con totales (histórico de Notion) no tienen líneas. La línea
# guarda el nombre: se lee aunque la partida ya no exista.
class CreateNetWorthSnapshots < ActiveRecord::Migration[8.1]
  def change
    create_table :net_worth_snapshots do |t|
      t.references :household, null: false, foreign_key: true, index: false
      t.date :date, null: false
      t.string :currency, limit: 3, null: false
      t.bigint :assets_cents, null: false
      t.bigint :liabilities_cents, null: false
      t.bigint :net_worth_cents, null: false
      t.string :source, null: false
      t.timestamps
    end

    add_index :net_worth_snapshots, [ :household_id, :date ], unique: true
    add_check_constraint :net_worth_snapshots, "source IN ('auto', 'manual')", name: "net_worth_snapshots_source_check"
    add_check_constraint :net_worth_snapshots, "assets_cents >= 0 AND liabilities_cents >= 0",
      name: "net_worth_snapshots_no_negativos"
    add_check_constraint :net_worth_snapshots, "net_worth_cents = assets_cents - liabilities_cents",
      name: "net_worth_snapshots_neto_cuadra"

    create_table :net_worth_lines do |t|
      t.references :net_worth_snapshot, null: false, foreign_key: { on_delete: :cascade }
      t.references :item, polymorphic: true, null: false, index: false
      t.string :label, null: false
      t.string :classification, null: false
      t.bigint :amount_cents, null: false
    end

    add_check_constraint :net_worth_lines, "item_type IN ('Account', 'Holding', 'Asset')", name: "net_worth_lines_item_type_check"
    add_check_constraint :net_worth_lines, "classification IN ('cash', 'investments', 'assets', 'liabilities')",
      name: "net_worth_lines_classification_check"
  end
end
