require "rails_helper"

# Verificación en dos pasos (US-0709)
RSpec.describe User::TwoFactor do
  let(:user) { create(:user).tap(&:prepare_two_factor!) }

  def code(at: Time.current) = ROTP::TOTP.new(user.otp_secret).at(at.to_i)
  def wrong = format("%06d", (code.to_i + 1) % 1_000_000)

  before { travel_to Time.zone.local(2027, 1, 15, 10, 0, 5) }

  it "solo queda activada con un código válido, y da diez códigos de recuperación" do
    expect(user.enable_two_factor!(wrong)).to be_nil
    expect(user.reload).not_to be_two_factor_enabled

    codes = user.enable_two_factor!(code)
    expect(user.reload).to be_two_factor_enabled
    expect(codes.uniq.size).to eq(10)
    expect(codes).to all(match(/\A[a-z2-9]{16}\z/))
    expect(user.enable_two_factor!(code)).to be_nil
  end

  it "ni el secreto ni los códigos de recuperación están en claro en la base de datos" do
    codes = user.enable_two_factor!(code)
    row = User.connection.select_one("SELECT * FROM users WHERE id = #{user.id}").to_json
    expect(row).to include("otp_secret")
    expect(row).not_to include(user.otp_secret)
    codes.each { |recovery| expect(row).not_to include(recovery) }
    expect(user.inspect).not_to include(user.otp_secret)
  end

  context "activada" do
    let!(:recovery) { user.enable_two_factor!(code) }

    before { travel 1.minute }

    it "un código no vale dos veces, ni el de otro momento" do
      used = code
      expect(user.use_second_factor!("#{used[0, 3]} #{used[3, 3]}")).to be_truthy
      expect(user.use_second_factor!(used)).to be_falsey
      expect(user.use_second_factor!(code(at: 1.minute.from_now))).to be_falsey
    end

    it "uno recién caducado vale 15 segundos más" do
      expired = code
      travel_to Time.zone.local(2027, 1, 15, 10, 1, 44)
      expect(user.use_second_factor!(expired)).to be_truthy
      expired = code
      travel_to Time.zone.local(2027, 1, 15, 10, 2, 16)
      expect(user.use_second_factor!(expired)).to be_falsey
    end

    it "un código de recuperación vale una vez, con guiones o en mayúsculas" do
      expect(user.use_second_factor!(recovery.first.upcase.scan(/.{4}/).join("-"))).to be_truthy
      expect(user.use_second_factor!(recovery.first)).to be_falsey
      expect(user.reload.otp_recovery_digests.size).to eq(9)
      expect(user.use_second_factor!(recovery.last)).to be_truthy
      expect(user.use_second_factor!("")).to be_falsey
      expect(user.use_second_factor!(nil)).to be_falsey
    end

    it "cinco fallos seguidos bloquean 15 minutos; un acierto antes vuelve a empezar" do
      4.times { user.use_second_factor!(wrong) }
      expect(user.use_second_factor!(code)).to be_truthy
      travel 1.minute
      4.times { user.use_second_factor!(wrong) }
      expect(user).not_to be_second_factor_locked
      user.use_second_factor!(wrong)
      expect(user).to be_second_factor_locked
      expect(user.use_second_factor!(code)).to be_falsey
      expect(user.use_second_factor!(recovery.first)).to be_falsey

      travel 14.minutes
      expect(user.use_second_factor!(code)).to be_falsey
      travel 2.minutes
      expect(user.use_second_factor!(code)).to be_truthy
    end

    it "al desactivarla no queda nada" do
      user.disable_two_factor!
      expect(user.reload.attributes.values_at("otp_secret", "otp_enabled_at", "otp_last_used_at", "otp_recovery_digests")).to eq([ nil, nil, nil, [] ])
    end
  end
end
