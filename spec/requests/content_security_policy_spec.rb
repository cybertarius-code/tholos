require "rails_helper"

# La cabecera Content-Security-Policy (TSK-0005)
RSpec.describe "Content-Security-Policy", type: :request do
  let(:csp) { response.headers["Content-Security-Policy"] }
  let(:nonces) { csp.scan(/'nonce-([^']*)'/).flatten.uniq }

  it "está en el login, con un nonce que no va vacío en la primera visita y es el de sus scripts" do
    get new_session_path
    expect(csp).to include("default-src 'self'", "script-src 'self' 'nonce-", "object-src 'none'", "frame-ancestors 'none'")
    expect(csp[/script-src[^;]*/]).not_to include("unsafe")
    expect(nonces.sole.length).to be >= 16
    inline = Nokogiri::HTML(response.body).css("script:not([src])")
    expect(inline).not_to be_empty
    expect(inline.map { |script| script["nonce"] }.uniq).to eq(nonces)
  end

  it "está en una página con sesión, y el nonce no cambia al navegar" do
    sign_in_as(create(:user, :with_household))
    first, second = Array.new(2) { get(dashboard_path) && response.headers["Content-Security-Policy"] }
    expect(first).to include("'nonce-")
    expect(second).to eq(first)
  end
end
