require "rails_helper"

# Lista de deseos (US-0408)
RSpec.describe WishlistItem do
  let(:household) { create(:household) }

  def item(**attributes)
    household.wishlist_items.new(name: "Portátil", **attributes)
  end

  it "nace deseado, con prioridad \"quiero\" y la moneda base del hogar" do
    wish = item(cost_input: "1.500")
    wish.save!

    expect(wish).to have_attributes(status: "wished", priority: "want", currency: household.base_currency, cost_cents: 150_000)
    expect(wish).not_to be_converted
  end

  it "el coste es opcional y, si se da, positivo" do
    expect(item(cost_input: "")).to be_valid
    expect(item(cost_input: "0")).not_to be_valid
    expect(item(cost_input: "abc").tap(&:valid?).errors[:cost]).to be_present
    expect(item(cost_input: "19,99").tap(&:valid?).cost_cents).to eq(1_999)
  end

  it "admite las tres prioridades y los tres estados, y nada más" do
    WishlistItem::PRIORITIES.product(WishlistItem::STATUSES).each do |priority, status|
      expect(item(priority: priority, status: status)).to be_valid
    end
    expect(item(priority: "urgent", status: "lost").tap(&:valid?).errors.attribute_names).to contain_exactly(:priority, :status)
  end

  it "la URL solo puede ser http(s)" do
    expect(item(url: "https://www.example.com/portatil")).to be_valid
    expect(item(url: "http://example.com")).to be_valid
    %w[ javascript:alert(1) ftp://example.com example.com https:// ].each do |url|
      expect(item(url: url).tap(&:valid?).errors[:url]).to be_present, url
    end
  end

  it "la base de datos rechaza URL que no sean http(s), coste no positivo y estados desconocidos" do
    wish = item.tap(&:save!)

    { url: "javascript:alert(1)", cost_cents: 0, status: "lost" }.each do |column, value|
      expect { WishlistItem.transaction(requires_new: true) { wish.update_column(column, value) } }
        .to raise_error(ActiveRecord::StatementInvalid, /wishlist_items_(url_http|coste_positivo|status_check)/)
    end
  end

  it "la categoría debe ser de gasto y del hogar" do
    expense = create(:category, household: household)
    income = create(:category, :income, household: household)
    foreign = create(:category)

    expect(item(category_id: expense.id)).to be_valid
    expect(item(category_id: income.id).tap(&:valid?).errors.details[:category_id]).to include(error: :not_expense)
    expect(item(category_id: foreign.id).tap(&:valid?).errors.details[:category_id]).to include(error: :invalid)
  end

  it "al borrar la categoría, el deseo se queda sin ella" do
    category = create(:category, household: household)
    wish = item(category_id: category.id).tap(&:save!)

    category.destroy!
    expect(wish.reload.category_id).to be_nil
  end

  it "la imagen: solo JPEG, PNG, HEIC o WebP, hasta 10 MB" do
    wish = item(image: Rack::Test::UploadedFile.new(file_fixture("recibo.jpg")))
    expect(wish).to be_valid

    pdf = item(image: Rack::Test::UploadedFile.new(file_fixture("factura.pdf")))
    expect(pdf.tap(&:valid?).errors.details[:image]).to include(error: :content_type)

    big = item(image: Rack::Test::UploadedFile.new(file_fixture("recibo.jpg")))
    allow(big.attachment_changes["image"].attachment.blob).to receive(:byte_size).and_return(11.megabytes)
    expect(big.tap(&:valid?).errors.details[:image]).to include(error: :too_large, size: 10)
  end

  it "ordena por prioridad y nombre" do
    nice = item(name: "Altavoz", priority: "nice").tap(&:save!)
    need = item(name: "Zapatillas", priority: "need").tap(&:save!)
    want = item(name: "Bici", priority: "want").tap(&:save!)

    expect(WishlistItem.where(household_id: household.id).ordered).to eq([ need, want, nice ])
  end
end

RSpec.describe WishlistItem, "#convert (US-0409)" do
  let(:household) { create(:household) }
  let(:wish) { household.wishlist_items.create!(name: "Portátil", cost_input: "1.500", priority: "need") }

  it "en hucha: sinking_fund con aportaciones, el coste como objetivo y el deseo enlazado" do
    goal = wish.convert("hucha")

    expect(goal).to be_persisted
    expect(goal).to have_attributes(name: "Portátil", kind: "sinking_fund", progress_source: "contributions",
                                    target_cents: 150_000, currency: wish.currency, priority: "high", starts_on: Date.current)
    expect(wish.reload).to have_attributes(goal_id: goal.id, status: "wished")
    expect(wish).to be_converted
  end

  it "en meta: ahorro que acumula; quiero → media y estaría bien → baja" do
    goal = household.wishlist_items.create!(name: "Bici", cost_input: "950", priority: "want").convert("meta")
    expect(goal).to have_attributes(kind: "savings", direction: "build_up", priority: "medium", target_cents: 95_000)

    expect(household.wishlist_items.create!(name: "Cafetera", cost_input: "300", priority: "nice").convert("meta").priority).to eq("low")
  end

  it "sin coste necesita un objetivo: sin él no crea nada" do
    free = household.wishlist_items.create!(name: "Auriculares")

    goal = free.convert("hucha")
    expect(goal).not_to be_persisted
    expect(goal.errors[:target]).to be_present
    expect(free.reload.goal_id).to be_nil
    expect(Goal.count).to eq(0)

    expect(free.convert("hucha", target_input: "200").target_cents).to eq(20_000)
  end

  it "funciona con el deseo cargado sin su hogar (strict_loading)" do
    expect(WishlistItem.find(wish.id).convert("hucha")).to be_persisted
  end

  it "no se convierte dos veces" do
    wish.convert("hucha")

    again = wish.convert("meta")
    expect(again).not_to be_persisted
    expect(again.errors.details[:base]).to include(error: :already_converted)
    expect(Goal.count).to eq(1)
  end

  it "si se borra la meta, el deseo vuelve a poder convertirse" do
    wish.convert("hucha").destroy!

    expect(wish.reload).to be_convertible
  end
end
