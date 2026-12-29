require "rails_helper"

RSpec.describe PasswordsMailer do
  it "lleva el asunto en español" do
    expect(described_class.reset(create(:user)).subject).to eq("Restablece tu contraseña")
  end
end
