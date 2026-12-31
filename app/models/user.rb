class User < ApplicationRecord
  include TwoFactor

  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :memberships, dependent: :destroy
  has_many :households, through: :memberships

  validates :email_address, presence: true, uniqueness: true
  validates :password, presence: true, length: { minimum: 12 }, if: -> { new_record? || !password.nil? }
  normalizes :email_address, with: ->(e) { e.strip.downcase }

  def self.create_with_household!(email:, password:, household_name: nil)
    transaction do
      user = create!(email_address: email, password: password)
      # shortcut: users no tiene columna de nombre; se usa la parte local del email hasta que exista
      default_name = I18n.t("households.new.title", name: user.email_address.split("@").first.capitalize)
      household = Household.create!(name: household_name.presence || default_name)
      Membership.create!(user: user, household: household, role: :owner)
      household.seed_default_categories!
      user
    end
  end
end
