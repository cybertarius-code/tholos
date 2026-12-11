require "rails_helper"

# Catálogo de valores (US-0501)
RSpec.describe Security do
  let(:household) { create(:household) }

  it "crea un valor con símbolo, ISIN, tipo, sector y moneda normalizados" do
    security = household.securities.create!(name: " Vanguard  FTSE All-World ", symbol: " vwce ", isin: "ie00 bk5b qt80",
                                            kind: "etf", sector: " Global ", currency: "eur")

    expect(security).to have_attributes(name: "Vanguard FTSE All-World", symbol: "VWCE", isin: "IE00BK5BQT80",
                                        sector: "Global", currency: "EUR", label: "Vanguard FTSE All-World (VWCE)")
  end

  it "toma la moneda base del hogar si no se indica" do
    household.update!(base_currency: "USD")

    expect(household.securities.create!(name: "Apple", kind: "stock").currency).to eq("USD")
  end

  it "no permite dos valores con el mismo símbolo en el hogar" do
    create(:security, household: household, symbol: "VWCE")
    duplicate = household.securities.new(name: "Otro", kind: "etf", symbol: "vwce")

    expect(duplicate.save).to be(false)
    expect(duplicate.errors.of_kind?(:symbol, :taken)).to be(true)
  end

  it "no permite dos valores con el mismo ISIN en el hogar" do
    create(:security, household: household, isin: "IE00BK5BQT80")
    duplicate = household.securities.new(name: "Otro", kind: "etf", isin: "IE00BK5BQT80")

    expect(duplicate.save).to be(false)
    expect(duplicate.errors.of_kind?(:isin, :taken)).to be(true)
  end

  it "permite varios valores sin símbolo ni ISIN, y el mismo símbolo en otro hogar" do
    create(:security, household: household)
    create(:security, household: household, symbol: "VWCE")

    expect(create(:security, household: household)).to be_persisted
    expect(create(:security, symbol: "VWCE")).to be_persisted
  end

  it "valida el ISIN, el tipo y la moneda" do
    security = household.securities.new(name: "Mal", kind: "derivative", isin: "ES123", currency: "XYZ")

    expect(security).not_to be_valid
    expect(security.errors.attribute_names).to include(:isin, :kind, :currency)
  end
end
