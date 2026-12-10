# Hitos de una meta (PRD-F4 §5, US-0405): tramos con fecha y estado para
# celebrar el avance. Se borran con su meta.
class CreateMilestones < ActiveRecord::Migration[8.1]
  def change
    create_table :milestones do |t|
      t.references :goal, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.date :due_on
      t.string :status, null: false, default: "todo"
      t.timestamps
    end

    add_check_constraint :milestones, "status IN ('todo', 'done', 'discarded')", name: "milestones_status_check"
  end
end
