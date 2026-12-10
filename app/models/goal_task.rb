# Tarea del plan de acción de una meta (PRD-F4 §5, US-0404). "Recurrente" es
# solo una marca visual: para mover dinero cada mes están los pagos
# recurrentes (F2) y las partidas de ahorro (F3).
class GoalTask < ApplicationRecord
  KINDS = %w[ one_time recurring ].freeze
  STATUSES = %w[ todo done discarded ].freeze

  belongs_to :goal

  enum :kind, KINDS.index_with(&:itself), default: :one_time, validate: true
  enum :status, STATUSES.index_with(&:itself), default: :todo, validate: true

  normalizes :name, with: ->(name) { name.squish }
  normalizes :notes, with: ->(notes) { notes.strip.presence }

  validates :name, presence: true, length: { maximum: 100 }
  validates :notes, length: { maximum: 1_000 }

  # Las pendientes primero, por fecha (sin fecha al final); después hechas y descartadas
  scope :ordered, -> {
    order(Arel.sql("CASE status WHEN 'todo' THEN 0 WHEN 'done' THEN 1 ELSE 2 END"),
          Arel.sql("due_on ASC NULLS LAST"), :id)
  }

  # Pendiente con la fecha ya pasada
  def overdue?(today = Date.current)
    todo? && due_on.present? && due_on < today
  end
end
