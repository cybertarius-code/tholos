# Deseo (PRD-F4 §5, US-0408): algo que se quiere comprar, con coste opcional,
# prioridad (necesito, quiero, estaría bien), categoría de gasto, tienda,
# enlace, imagen y estado. Puede convertirse en meta o hucha (US-0409).
class WishlistItem < ApplicationRecord
  include ConstraintViolationErrors

  PRIORITIES = %w[ need want nice ].freeze
  STATUSES = %w[ wished purchased discarded ].freeze
  # Solo imágenes (sin PDF), con los límites de los recibos (ADR-0016)
  IMAGE_CONTENT_TYPES = %w[ image/jpeg image/png image/heic image/webp ].freeze
  IMAGE_MAX_SIZE = 10.megabytes

  belongs_to :household
  belongs_to :category, optional: true
  # La meta o hucha creada desde el deseo (US-0409)
  belongs_to :goal, optional: true

  has_one_attached :image do |attachable|
    attachable.variant :thumb, resize_to_limit: [ 600, 600 ]
  end

  enum :priority, PRIORITIES.index_with(&:itself), default: :want, prefix: true, validate: true
  enum :status, STATUSES.index_with(&:itself), default: :wished, validate: true

  monetize :cost_cents, with_model_currency: :currency, allow_nil: true, disable_validation: true

  constraint_error "wishlist_items_coste_positivo", :cost, :must_be_positive
  constraint_error "wishlist_items_url_http", :url, :not_http
  constraint_error "wishlist_items_category_household_fk", :category_id, :invalid

  normalizes :name, with: ->(name) { name.squish }
  normalizes :store, with: ->(store) { store.squish.presence }
  normalizes :url, with: ->(url) { url.strip.presence }
  normalizes :notes, with: ->(notes) { notes.strip.presence }
  normalizes :currency, with: ->(currency) { currency.strip.upcase }

  validates :name, presence: true, length: { maximum: 100 }
  validates :store, length: { maximum: 100 }
  validates :notes, length: { maximum: 1_000 }
  validates :currency, format: { with: /\A[A-Z]{3}\z/ }
  validate :cost_is_valid
  validate :url_is_valid
  validate :category_is_valid
  validate :image_is_valid

  before_validation :set_currency
  before_validation :apply_cost_input

  # Por prioridad (lo que se necesita primero) y nombre
  scope :ordered, -> {
    order(Arel.sql("CASE priority WHEN 'need' THEN 0 WHEN 'want' THEN 1 ELSE 2 END"), :name, :id)
  }

  # El coste del formulario, con coma decimal ("1.500", "19,99"); vacío = sin coste
  def cost_input
    return @cost_input if defined?(@cost_input)

    format("%.2f", cost_cents.to_d / 100).tr(".", ",") if cost_cents
  end

  def cost_input=(value)
    @cost_input = value.to_s.strip
  end

  # --- Convertir en hucha o meta (US-0409) ---

  CONVERSIONS = { "hucha" => "sinking_fund", "meta" => "savings" }.freeze
  GOAL_PRIORITIES = { "need" => "high", "want" => "medium", "nice" => "low" }.freeze

  # Ya se está ahorrando para él
  def converted?
    goal_id.present?
  end

  def convertible?
    wished? && !converted?
  end

  # Crea la hucha (o meta de ahorro) con los datos del deseo y la enlaza, en
  # una transacción. El objetivo es el coste o, si no hay, el que se indique.
  # Devuelve la meta: sin guardar y con los errores si algo falla.
  def convert(to, target_input: nil)
    goal = Goal.new(household: household_record, name: name, kind: CONVERSIONS.fetch(to), currency: currency, progress_source: "contributions",
                               priority: GOAL_PRIORITIES.fetch(priority), starts_on: Date.current,
                               target_input: target_input.presence || cost_input.to_s)
    with_lock do
      if convertible?
        goal.save && update!(goal: goal)
      else
        goal.errors.add(:base, :already_converted)
      end
      raise ActiveRecord::Rollback if goal.errors.any?
    end
    goal
  end

  private
    # Sin pasar por la asociación si no está cargada: con strict_loading no se
    # carga perezosamente
    def household_record
      association(:household).loaded? ? household : Household.find_by(id: household_id)
    end

    def set_currency
      self.currency = household_record&.base_currency if currency.blank?
    end

    def apply_cost_input
      return unless defined?(@cost_input)

      amount = Transaction.parse_amount_input(@cost_input)
      self.cost_cents = (amount * 100).round(0, BigDecimal::ROUND_HALF_UP).to_i if amount
      self.cost_cents = nil if @cost_input.blank?
    end

    def cost_is_valid
      if defined?(@cost_input) && @cost_input.present? && Transaction.parse_amount_input(@cost_input).nil?
        errors.add(:cost, :not_a_number)
      elsif cost_cents && !cost_cents.positive?
        errors.add(:cost, :must_be_positive)
      end
    end

    # Solo http(s): se enlaza desde la galería
    def url_is_valid
      return if url.blank?

      uri = URI.parse(url)
      errors.add(:url, :not_http) unless uri.is_a?(URI::HTTP) && uri.host.present?
    rescue URI::InvalidURIError
      errors.add(:url, :not_http)
    end

    # Una categoría de gasto del hogar (la del gasto que será al comprarlo)
    def category_is_valid
      return if category_id.nil?

      candidate = Category.find_by(id: category_id)
      if candidate.nil? || candidate.household_id != household_id
        errors.add(:category_id, :invalid)
      elsif !candidate.expense?
        errors.add(:category_id, :not_expense)
      end
    end

    # Solo el fichero recién elegido; el tipo, el que detecta Active Storage
    def image_is_valid
      blob = attachment_changes["image"]&.attachment&.blob
      return unless blob

      if IMAGE_CONTENT_TYPES.exclude?(blob.content_type)
        errors.add(:image, :content_type)
      elsif blob.byte_size > IMAGE_MAX_SIZE
        errors.add(:image, :too_large, size: IMAGE_MAX_SIZE / 1.megabyte)
      end
    end
end
