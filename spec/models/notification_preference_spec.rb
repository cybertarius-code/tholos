require "rails_helper"

RSpec.describe NotificationPreference do
  let(:membership) { create(:membership) }

  it "ofrece todos los avisos, apagados, a quien no ha tocado los ajustes" do
    preferences = described_class.for(membership.user, membership.household)

    expect(preferences.map(&:kind)).to eq(described_class::KINDS)
    expect(preferences).to all(be_new_record)
    expect(preferences.map(&:enabled)).to all(be(false))
    expect(preferences.first.days_before).to eq(3)
  end

  it "solo admite de 0 a 30 días de antelación, y solo en los vencimientos" do
    expect(build(:notification_preference, membership: membership, days_before: 31)).not_to be_valid
    expect(build(:notification_preference, membership: membership, days_before: nil)).not_to be_valid
    expect(build(:notification_preference, membership: membership, kind: "goal_behind")).to be_valid
  end

  it "exige ser miembro del hogar y se borra al dejarlo" do
    outsider = build(:notification_preference, user: create(:user), household: membership.household)
    expect(outsider.save).to be(false)
    expect(outsider.errors).to be_of_kind(:household_id, :invalid)

    preference = create(:notification_preference, membership: membership)
    membership.destroy!
    expect(described_class.exists?(preference.id)).to be(false)
  end
end
