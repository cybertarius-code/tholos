require "rails_helper"

# Bienes (US-0505)
RSpec.describe Asset do
  let(:household) { create(:household) }
  let(:loan) { create(:account, household: household, kind: "loan", opening_balance_cents: -800_000) }

  it "se da de alta con el precio escrito con coma y la moneda base del hogar" do
    asset = household.assets.create!(name: "  Coche ", category: "vehicle", usage: "", purchase_price_input: "12.000,50")

    expect(asset.reload).to have_attributes(usage: nil, purchase_price_cents: 1_200_050, currency: "EUR",
                                            include_in_net_worth: true, name_in_database: "Coche")
  end

  it "el precio de compra es opcional, pero no puede ser negativo ni un texto" do
    expect(build(:asset, household: household, purchase_price_input: "")).to be_valid
    { "-5" => :negative, "mucho" => :not_a_number }.each do |input, error|
      asset = build(:asset, household: household, purchase_price_input: input)
      expect(asset).not_to be_valid
      expect(asset.errors.details[:purchase_price]).to eq([ { error: error } ])
    end
  end

  it "exige categoría y no admite usos desconocidos" do
    asset = build(:asset, household: household, category: nil, usage: "raro")

    expect(asset).not_to be_valid
    expect(asset.errors.attribute_names).to contain_exactly(:category, :usage)
  end

  describe "préstamo vinculado" do
    it "admite un préstamo del hogar" do
      expect(build(:asset, household: household, loan_account_id: loan.id)).to be_valid
    end

    it "rechaza el de otro hogar, una cuenta que no es préstamo y otra moneda" do
      accounts = {
        invalid: create(:account, kind: "loan"),
        not_loan: create(:account, household: household, kind: "checking"),
        currency_mismatch: create(:account, household: household, kind: "loan", currency: "USD")
      }
      accounts.each do |error, account|
        asset = build(:asset, household: household, loan_account_id: account.id)
        expect(asset).not_to be_valid
        expect(asset.errors.details[:loan_account_id]).to eq([ { error: error } ])
      end
    end

    it "la BD exige el mismo hogar y la misma moneda" do
      asset = create(:asset, household: household)
      foreign = create(:account, kind: "loan")
      dollars = create(:account, household: household, kind: "loan", currency: "USD")

      expect { described_class.transaction(requires_new: true) { asset.update_column(:loan_account_id, foreign.id) } }
        .to raise_error(ActiveRecord::StatementInvalid, /assets_loan_household_fk/)
      expect { described_class.transaction(requires_new: true) { asset.update_column(:loan_account_id, dollars.id) } }
        .to raise_error(ActiveRecord::StatementInvalid, /assets_loan_currency_fk/)
    end

    it "la cuenta de préstamo no se borra ni cambia de moneda mientras financie un bien" do
      create(:asset, household: household, loan_account_id: loan.id)

      expect(loan.destroy).to be(false)
      expect(loan.reload.update(currency: "USD")).to be(false)
      expect(loan.errors.details[:currency]).to eq([ { error: :locked } ])
    end
  end

  describe Asset::Summary do
    def summary_of(asset, on: Date.current)
      described_class.for(Asset.where(id: asset.id).includes(:loan_account).to_a, on: on).sole
    end

    it "bien con préstamo: el valor es completo y el neto resta la deuda pendiente" do
      summary = summary_of(create(:asset, household: household, loan_account_id: loan.id))

      expect(summary).to have_attributes(value_cents: 1_200_000, loan_balance_cents: -800_000, net_cents: 400_000)
    end

    it "préstamo cancelado: el neto es el valor completo" do
      loan.adjust_balance!(to_cents: 0, on: Date.current)
      summary = summary_of(create(:asset, household: household, loan_account_id: loan.id))

      expect(summary).to have_attributes(value_cents: 1_200_000, net_cents: 1_200_000)
    end

    it "sin préstamo, el neto es el valor; sin precio, vale 0 y lo dice" do
      expect(summary_of(create(:asset, household: household))).to have_attributes(net_cents: 1_200_000, valued?: true)
      expect(summary_of(create(:asset, household: household, purchase_price_cents: nil))).to have_attributes(value_cents: 0, valued?: false)
    end
  end
end
