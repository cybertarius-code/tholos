# Lo común de las tareas del plan (US-0404) y los hitos (US-0405) de una
# meta: nombre, fecha opcional y estado pendiente, hecho o descartado.
module GoalStep
  extend ActiveSupport::Concern

  STATUSES = %w[ todo done discarded ].freeze

  included do
    belongs_to :goal

    enum :status, STATUSES.index_with(&:itself), default: :todo, validate: true

    normalizes :name, with: ->(name) { name.squish }

    validates :name, presence: true, length: { maximum: 100 }
  end

  # Pendiente con la fecha ya pasada
  def overdue?(today = Date.current)
    todo? && due_on.present? && due_on < today
  end
end
