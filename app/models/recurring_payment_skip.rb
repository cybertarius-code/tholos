# Una ocurrencia saltada (US-0205): ese día el pago no genera movimiento
class RecurringPaymentSkip < ApplicationRecord
  belongs_to :recurring_payment

  validates :date, presence: true
end
