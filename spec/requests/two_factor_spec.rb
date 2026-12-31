require "rails_helper"

# Verificación en dos pasos: activar, entrar y desactivar (US-0709)
RSpec.describe "Verificación en dos pasos", type: :request do
  let(:user) { create(:user, :with_household) }
  let(:password) { "password1234" }

  before do
    Rails.cache.clear
    travel_to Time.zone.local(2027, 1, 15, 10, 0, 5)
  end

  def code = ROTP::TOTP.new(user.reload.otp_secret).at(Time.now.to_i)
  def wrong = format("%06d", (code.to_i + 1) % 1_000_000)
  def enter_password(value = password) = post(session_path, params: { email_address: user.email_address, password: value })
  def enter_code(value, **options) = post(session_second_factor_path, params: { otp_code: value }, **options)

  def enable
    user.prepare_two_factor!
    user.enable_two_factor!(code).tap { travel 1.minute }
  end

  def expect_signed_out
    get accounts_path
    expect(response).to redirect_to(new_session_path)
  end

  describe "al entrar" do
    it "quien no la tiene activada entra como siempre" do
      enter_password
      expect(response).to redirect_to(dashboard_url)
    end

    it "con la contraseña correcta todavía no ha entrado; con el código, sí, y a la página a la que iba" do
      enable
      get goals_path
      expect { enter_password }.not_to change(Session, :count)
      expect(response).to redirect_to(session_second_factor_path)
      expect_signed_out
      get session_second_factor_path
      expect(response.body).to include("one-time-code")

      get goals_path
      enter_code(code)
      expect(response).to redirect_to(goals_url)
      get accounts_path
      expect(response).to have_http_status(:ok)
    end

    it "un código incorrecto o repetido no entra" do
      enable
      enter_password
      enter_code(wrong)
      expect(response).to redirect_to(session_second_factor_path)
      expect(flash[:error]).to eq(I18n.t("sessions.second_factors.create.invalid"))
      expect_signed_out

      used = code
      enter_code(used)
      delete session_path
      enter_password
      enter_code(used)
      expect(response).to redirect_to(session_second_factor_path)
      expect_signed_out
    end

    it "tras cinco incorrectos, el sexto no entra aunque sea bueno y venga de otra red" do
      enable
      5.times do |i|
        enter_password
        enter_code(wrong, env: { "REMOTE_ADDR" => "203.0.113.#{i}" })
      end
      expect(flash[:error]).to eq(I18n.t("sessions.second_factors.create.locked"))
      enter_code(code, env: { "REMOTE_ADDR" => "198.51.100.9" })
      expect(response).to redirect_to(session_second_factor_path)
      expect_signed_out
    end

    it "un código de recuperación entra una sola vez" do
      recovery = enable.first
      enter_password
      enter_code(recovery)
      expect(response).to redirect_to(dashboard_url)
      delete session_path
      enter_password
      enter_code(recovery)
      expect(response).to redirect_to(session_second_factor_path)
    end

    it "sin la contraseña, a los 10 minutos o si la contraseña ha cambiado, hay que empezar de nuevo" do
      enable
      enter_code(code)
      expect(response).to redirect_to(new_session_path)

      enter_password("otra-contraseña")
      get session_second_factor_path
      expect(response).to redirect_to(new_session_path)

      enter_password
      travel 11.minutes
      enter_code(code)
      expect(response).to redirect_to(new_session_path)

      enter_password
      user.update!(password: "nuevapassword1234")
      enter_code(code)
      expect(response).to redirect_to(new_session_path)
      expect_signed_out
    end

    it "al cambiar la contraseña con el enlace del correo, el código se sigue pidiendo" do
      enable
      put password_path(user.password_reset_token), params: { password: "nuevapassword1234", password_confirmation: "nuevapassword1234" }
      expect(response).to redirect_to(new_session_path)
      expect_signed_out
      enter_password("nuevapassword1234")
      expect(response).to redirect_to(session_second_factor_path)
      expect_signed_out
    end
  end

  describe "en Ajustes" do
    before { sign_in_as(user) }

    it "se activa con el código, y los de recuperación se ven una sola vez y no se guardan en caché" do
      get settings_two_factor_path
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.body).to include("<svg", user.reload.otp_secret.scan(/.{4}/).join(" "))
      secret = user.otp_secret
      get settings_two_factor_path
      expect(user.reload.otp_secret).to eq(secret)

      post settings_two_factor_path, params: { otp_code: wrong }
      expect(response).to redirect_to(settings_two_factor_path)
      expect(user.reload).not_to be_two_factor_enabled

      post settings_two_factor_path, params: { otp_code: code }
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to include("no-store")
      codes = Nokogiri::HTML(response.body).css("#recovery_codes li").map { |item| item.text.strip }
      expect(codes.size).to eq(10)

      get settings_two_factor_path
      expect(response.body).not_to include(codes.first)
      expect(response.body).not_to include("<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink", secret)
      expect(response.body).to include("Te quedan 10 códigos")
    end

    it "se desactiva con la contraseña y un código, nunca con uno solo de los dos" do
      enable
      [ { password: password, otp_code: wrong }, { password: "otra", otp_code: code }, { otp_code: code }, { password: password } ].each do |params|
        delete settings_two_factor_path, params: params
        expect(flash[:error]).to eq(I18n.t("settings.two_factors.destroy.invalid"))
        expect(user.reload).to be_two_factor_enabled
      end

      delete settings_two_factor_path, params: { password: password, otp_code: code }
      expect(response).to redirect_to(settings_sessions_path)
      expect(user.reload).not_to be_two_factor_enabled
    end
  end

  it "ni el código ni el secreto llegan a los logs" do
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    allow(ActionController::Base).to receive(:logger).and_return(logger)
    allow(ActiveRecord::Base).to receive(:logger).and_return(logger)
    allow(Rails).to receive(:logger).and_return(logger)
    enable
    enter_password
    sent = code
    enter_code(sent)
    expect(output.string).to include("[FILTERED]", "UPDATE")
    expect(output.string).not_to include(user.otp_secret)
    expect(output.string).not_to match(/otp_code"\s*=>\s*"#{sent}/)
  end
end
