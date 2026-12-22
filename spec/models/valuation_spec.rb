require "rails_helper"

# Valoraciones de un bien (US-0506)
RSpec.describe Valuation do
  let(:flat) { create(:asset, category: "property", purchase_price_cents: 20_000_000) }

  it "guarda el valor escrito con puntos de miles; cero vale, negativo o vacío no" do
    expect(described_class.create!(asset: flat, date: "2026-12-01", value_input: "230.000").value_cents).to eq(23_000_000)
    expect(build(:valuation, asset: flat, value_input: "0")).to be_valid
    { "" => :blank, "-1" => :negative, "x" => :not_a_number }.each do |input, error|
      valuation = build(:valuation, asset: flat, value_input: input)
      expect(valuation).not_to be_valid
      expect(valuation.errors.details[:value]).to eq([ { error: error } ])
    end
  end

  it "una por bien y día, también en la BD" do
    create(:valuation, asset: flat, date: Date.new(2026, 12, 1))
    duplicate = build(:valuation, asset: flat, date: Date.new(2026, 12, 1))

    expect(duplicate.save).to be(false)
    expect(duplicate.errors.details[:date]).to eq([ { error: :taken } ])
  end

  it "latest_for da la última hasta la fecha de cada bien, en una consulta" do
    car = create(:asset, household: flat.household)
    create(:valuation, asset: flat, date: Date.new(2026, 1, 1), value_cents: 1)
    create(:valuation, asset: flat, date: Date.new(2026, 6, 1), value_cents: 2)
    create(:valuation, asset: flat, date: Date.new(2026, 12, 31), value_cents: 3)

    latest = described_class.latest_for([ flat.id, car.id ], on: Date.new(2026, 12, 1))
    expect(latest.transform_values(&:value_cents)).to eq(flat.id => 2)
  end

  describe "valor actual del bien" do
    def summary(on:)
      Asset::Summary.for(Asset.where(id: flat.id).includes(:loan_account).to_a, on: on).sole
    end

    it "es la última valoración hasta la fecha y, antes de la primera, el precio de compra" do
      create(:valuation, asset: flat, date: Date.new(2026, 6, 1), value_cents: 23_000_000)

      expect(summary(on: Date.new(2026, 5, 31)).value_cents).to eq(20_000_000)
      expect(summary(on: Date.new(2026, 6, 1)).value_cents).to eq(23_000_000)
    end

    it "una valoración de 0 manda sobre el precio de compra" do
      create(:valuation, asset: flat, date: Date.new(2026, 6, 1), value_cents: 0)

      expect(summary(on: Date.new(2026, 6, 2))).to have_attributes(value_cents: 0, valued?: true)
    end
  end

  it "la moneda del bien no cambia mientras tenga valoraciones; al borrarlo, se van con él" do
    valuation = create(:valuation, asset: flat)

    expect(flat.update(currency: "USD")).to be(false)
    expect(flat.errors.details[:currency]).to eq([ { error: :locked } ])
    flat.reload.destroy!
    expect(described_class.exists?(valuation.id)).to be(false)
  end
end
