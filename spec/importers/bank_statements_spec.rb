require "rails_helper"

# Texto que se propone para una regla (US-0605). Conceptos inventados, con las
# formas vistas en SPK-0008 §1.
RSpec.describe BankStatements, ".suggested_pattern" do
  {
    "COMPRA TARJ. 1234XXXXXXXX5678 FARMACIA SOL" => "FARMACIA SOL",
    "COMPRA TARJ. 1234XXXXXXXX5678 PANADERÍA EL TRIGO-MADRID" => "PANADERÍA EL TRIGO-MADRID",
    "COMPRA TARJ. 1234XXXXXXXX5678 GASOLINERA 00123 LUGO" => "GASOLINERA",
    "ADEUDO RECIBO 00012345678 LUZ FICTICIA SA" => "LUZ FICTICIA SA",
    "ADEUDO RECIBO LUZ FICTICIA SA REF. B12345678" => "ADEUDO RECIBO LUZ FICTICIA SA REF.",
    "TRANSFERENCIA A PERSONA FICTICIA" => "TRANSFERENCIA A PERSONA FICTICIA",
    "ABONO TRANSFERENCIA 12/01/2026 EMPRESA FICTICIA" => "EMPRESA FICTICIA",
    "PAGO BIZUM A PERSONA FICTICIA" => "PAGO BIZUM A PERSONA FICTICIA",
    "PARA AHORRO SABADELL" => "PARA AHORRO SABADELL",
    "COMISIÓN DIVISA" => "COMISIÓN DIVISA",
    "COMPRA TARJ. 1234XXXXXXXX5678" => "COMPRA TARJ.",
    "AMAZON* 1A2BC3DE4" => "AMAZON",
    "Tienda*AB1CD2EF3" => "Tienda",
    "SUPERMERCADO LUNA 1234" => "SUPERMERCADO LUNA",
    "0001234567" => nil
  }.each do |concept, pattern|
    it "#{concept} → #{pattern.inspect}" do
      expect(described_class.suggested_pattern(concept)).to eq(pattern)
      next if pattern.nil?

      rule = CategorizationRule.new(pattern: pattern)
      expect(rule.matches?(concept: concept, amount_cents: -100, account_id: 1)).to be(true)
    end
  end
end
