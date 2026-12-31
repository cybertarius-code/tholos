require "rails_helper"

RSpec.describe "/up", type: :request do
  it "responde 200 sin sesión" do
    get "/up"
    expect(response).to have_http_status(:ok)
  end

  it "responde 503 con la base de datos caída, también en JSON" do
    allow(ActiveRecord::Base).to receive(:with_connection).and_raise(ActiveRecord::ConnectionNotEstablished)
    [ "/up", "/up.json" ].each do |path|
      get path
      expect(response).to have_http_status(:service_unavailable)
    end
  end
end
