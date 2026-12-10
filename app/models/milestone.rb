# Hito de una meta (PRD-F4 §5, US-0405): un tramo con fecha y estado
# (pendiente, conseguido o descartado).
class Milestone < ApplicationRecord
  include GoalStep

  STATUSES = GoalStep::STATUSES

  # En orden cronológico; sin fecha al final
  scope :ordered, -> { order(Arel.sql("due_on ASC NULLS LAST"), :id) }
end
