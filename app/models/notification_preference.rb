# Un aviso por email que un usuario puede activar en un hogar (US-0608). Todos
# nacen apagados: sin fila, no se envía nada.
class NotificationPreference < ApplicationRecord
  include ConstraintViolationErrors

  # Los que van juntos en el correo diario
  DAILY_KINDS = %w[ upcoming_payment budget_exceeded goal_behind ].freeze
  # El resumen de los lunes va en su propio correo (US-0614)
  KINDS = [ *DAILY_KINDS, "weekly_summary" ].freeze
  DEFAULT_DAYS_BEFORE = 3
  DAYS_BEFORE = (0..30)

  # Enlace de baja de los correos: firmado, con este propósito y caducidad (KB-0007)
  UNSUBSCRIBE_PURPOSE = "unsubscribe".freeze
  UNSUBSCRIBE_EXPIRES_IN = 60.days

  belongs_to :user
  belongs_to :household

  enum :kind, KINDS.index_with(&:itself), validate: true

  constraint_error "notification_preferences_membership_fk", :household_id, :invalid

  validates :kind, uniqueness: { scope: %i[ user_id household_id ] }
  validates :days_before, numericality: { only_integer: true, in: DAYS_BEFORE }, if: :upcoming_payment?

  scope :enabled, -> { where(enabled: true) }
  scope :weekly, -> { where(kind: "weekly_summary") }
  scope :daily, -> { where(kind: DAILY_KINDS) }

  # Las de un usuario en un hogar, una por tipo; las que no existen, sin guardar
  def self.for(user, household)
    saved = where(user_id: user.id, household_id: household.id).index_by(&:kind)
    KINDS.map do |kind|
      saved[kind] || new(user: user, household: household, kind: kind,
                         days_before: (DEFAULT_DAYS_BEFORE if kind == "upcoming_payment"))
    end
  end

  # De un usuario (todo el correo diario) o de una preferencia (solo ese aviso)
  def self.unsubscribe_token(record)
    record.to_sgid(for: UNSUBSCRIBE_PURPOSE, expires_in: UNSUBSCRIBE_EXPIRES_IN).to_s
  end

  # Las preferencias que apaga un enlace de baja, o nil si no vale
  def self.from_unsubscribe_token(token)
    case record = GlobalID::Locator.locate_signed(token, for: UNSUBSCRIBE_PURPOSE, only: [ User, NotificationPreference ])
    when User then daily.where(user_id: record.id)
    when NotificationPreference then where(id: record.id)
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end
end
