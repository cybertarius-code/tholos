require "rails_helper"

RSpec.describe "Avisos por email", type: :request do
  let(:membership) { create(:membership) }
  let(:user) { membership.user }
  let(:household) { membership.household }

  describe "ajustes" do
    before { sign_in_as(user) }

    it "se llega desde Ajustes y empiezan apagados" do
      get settings_path
      expect(response.body).to include(settings_notifications_path)

      get settings_notifications_path
      expect(response.body).to include(user.email_address)
      expect(Nokogiri::HTML(response.body).css("input[type=checkbox][checked]")).to be_empty
    end

    it "guarda los elegidos solo para este usuario" do
      patch settings_notifications_path, params: { preferences: {
        upcoming_payment: { enabled: "1", days_before: "5" }, budget_exceeded: { enabled: "0" }, goal_behind: { enabled: "1" }
      } }

      expect(response).to redirect_to(settings_notifications_path)
      expect(NotificationPreference.enabled.pluck(:user_id, :household_id, :kind, :days_before))
        .to contain_exactly([ user.id, household.id, "upcoming_payment", 5 ], [ user.id, household.id, "goal_behind", nil ])
    end

    it "no guarda nada si la antelación no vale" do
      patch settings_notifications_path, params: { preferences: { upcoming_payment: { enabled: "1", days_before: "90" }, goal_behind: { enabled: "1" } } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(NotificationPreference.count).to eq(0)
    end
  end

  describe "baja desde el correo, sin sesión" do
    let!(:preference) { create(:notification_preference, membership: membership) }
    let!(:goals) { create(:notification_preference, membership: membership, kind: "goal_behind") }
    let!(:other) { create(:notification_preference) }
    let(:token) { NotificationPreference.unsubscribe_token(user) }

    it "abrir el enlace pregunta y no cambia nada; confirmar apaga los avisos de ese usuario" do
      get unsubscription_path(token)
      expect(response).to have_http_status(:ok)
      expect(NotificationPreference.enabled.count).to eq(3)

      post unsubscription_path(token)
      expect(response).to have_http_status(:ok)
      expect(NotificationPreference.enabled).to contain_exactly(other)
    end

    it "el enlace de un aviso apaga solo ese" do
      post unsubscription_path(NotificationPreference.unsubscribe_token(goals))

      expect(NotificationPreference.enabled).to contain_exactly(preference, other)
    end

    it "acepta el POST con un clic, sin token CSRF" do
      with_forgery_protection do
        post unsubscription_path(token), params: { "List-Unsubscribe" => "One-Click" }
      end

      expect(response).to have_http_status(:ok)
      expect(preference.reload).not_to be_enabled
    end

    it "rechaza un enlace caducado, manipulado, de otro propósito o de otro modelo" do
      expired = token
      tampered = token.sub(/\A./) { |char| char == "A" ? "B" : "A" }
      tokens = [ tampered, user.to_sgid(for: "otro").to_s, user.to_sgid.to_s, household.to_sgid(for: "unsubscribe").to_s ]
      tokens.each do |invalid|
        post unsubscription_path(invalid)
        expect(response).to have_http_status(:not_found)
      end

      travel_to 61.days.from_now
      post unsubscription_path(expired)
      expect(response).to have_http_status(:not_found)
      expect(NotificationPreference.enabled.count).to eq(3)
    end

    def with_forgery_protection
      previous = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      yield
    ensure
      ActionController::Base.allow_forgery_protection = previous
    end
  end
end
