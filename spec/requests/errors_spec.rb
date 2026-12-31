require "rails_helper"

# El panel de errores, solo para quien administra el servidor (US-0708)
RSpec.describe "Errores", type: :request do
  let(:operator) { create(:user, :with_household, email_address: "operador@example.com") }
  let(:operator_email) { "Operador@example.com" }

  before do
    load_schema(:errors)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("SOLIDERRORS_EMAIL_TO").and_return(operator_email)
  end

  it "404 sin sesión y con cualquier otro usuario, aunque sea owner de su hogar" do
    get "/errores"
    expect(response).to have_http_status(:not_found)

    owner = create(:user, :with_household)
    expect(Membership.find_by!(user: owner).role).to eq("owner")
    sign_in_as(owner)
    [ "/errores", "/errores/1", "/errores/api/errors" ].each do |path|
      get path
      expect(response).to have_http_status(:not_found)
    end
  end

  it "el operador los ve" do
    SolidErrors::Error.create!(exception_class: "RuntimeError", message: "roto", severity: "error", source: "application", fingerprint: "a")
      .then { |error| SolidErrors::Occurrence.create!(error_id: error.id, context: {}) }
    sign_in_as(operator)
    get "/errores"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("RuntimeError")
  end

  context "sin operador configurado" do
    let(:operator_email) { nil }

    it "no los ve nadie" do
      sign_in_as(operator)
      get "/errores"
      expect(response).to have_http_status(:not_found)
    end
  end
end
