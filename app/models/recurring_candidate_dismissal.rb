# Un candidato a recurrente descartado (US-0609): no se vuelve a proponer
class RecurringCandidateDismissal < ApplicationRecord
  belongs_to :household

  validates :payee_key, presence: true, length: { maximum: 255 }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
end
