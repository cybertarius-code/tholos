# Plan de acción de una meta (PRD-F4 §5, US-0404): tareas puntuales o
# recurrentes con fecha y estado. "Recurrente" es solo una marca: no genera
# movimientos ni tiene frecuencia. Se borran con su meta.
class CreateGoalTasks < ActiveRecord::Migration[8.1]
  def change
    create_table :goal_tasks do |t|
      t.references :goal, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :kind, null: false, default: "one_time"
      t.date :due_on
      t.string :status, null: false, default: "todo"
      t.text :notes
      t.timestamps
    end

    add_check_constraint :goal_tasks, "kind IN ('one_time', 'recurring')", name: "goal_tasks_kind_check"
    add_check_constraint :goal_tasks, "status IN ('todo', 'done', 'discarded')", name: "goal_tasks_status_check"
  end
end
