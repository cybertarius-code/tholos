require "rails_helper"

RSpec.describe "Navigation", type: :request do
  let(:user) { create(:user, :with_household) }

  before { sign_in_as(user) }

  it "renders the dashboard with an empty state" do
    get dashboard_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("recurring_payments.upcoming.title"))
  end

  %i[ settings ].each do |section|
    it "renders #{section} as coming soon" do
      get public_send("#{section}_path")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("coming_soon.title"))
    end
  end

  %i[ accounts transactions goals wishlist_items ].each do |section|
    it "renders #{section} as a real section, not coming soon" do
      get public_send("#{section}_path")

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(I18n.t("coming_soon.title"))
    end
  end

  it "net worth opens the investments until the summary exists (US-0503)" do
    get net_worth_path

    expect(response).to redirect_to(holdings_path)
    follow_redirect!
    expect(response.body).not_to include(I18n.t("coming_soon.title"))
  end

  it "links to categories from settings" do
    get settings_path

    expect(response.body).to include(%(href="#{categories_path}"))
  end

  it "renders the budget as a real section, not coming soon (US-0301)" do
    get budgets_path
    follow_redirect!

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include(I18n.t("coming_soon.title"))
  end
end
