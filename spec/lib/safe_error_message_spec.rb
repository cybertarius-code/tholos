require "rails_helper"

RSpec.describe SafeErrorMessage do
  def message(text) = described_class.call(StandardError.new(text))

  it "quita el valor citado y conserva lo que ayuda a arreglarlo" do
    expect(message(%(PG::InvalidTextRepresentation: ERROR:  invalid input syntax for type bigint: "Mercadona"\nLINE 1: ...))).to eq("PG::InvalidTextRepresentation: ERROR:  invalid input syntax for type bigint: […]")
    expect(message(%(invalid input syntax for type date: "dos\nlíneas"))).to eq("invalid input syntax for type date: […]")
    expect(message(%(invalid value for BigDecimal(): "12,34"))).to eq("invalid value for BigDecimal(): […]")
    expect(message(%(ERROR:  value "99999999999" is out of range for type integer))).to eq("ERROR:  value […] is out of range for type integer")
    expect(message("99999999999999999999 is out of range for ActiveModel::Type::Integer with limit 8 bytes")).to eq("[…] is out of range for ActiveModel::Type::Integer with limit 8 bytes")
    expect(message(%(ERROR:  relation "accounts" does not exist))).to eq(%(ERROR:  relation "accounts" does not exist))
    expect(message("")).to eq("")
  end
end
