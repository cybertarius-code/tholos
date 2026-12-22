# Una partida guardada en un snapshot (US-0508), con su signo. `item` puede ya
# no existir; `label` es el nombre que tenía.
class NetWorthLine < ApplicationRecord
  belongs_to :snapshot, class_name: "NetWorthSnapshot", foreign_key: :net_worth_snapshot_id, inverse_of: :lines
  belongs_to :item, polymorphic: true

  enum :classification, NetWorth::CLASSIFICATIONS.index_with(&:itself), prefix: true, validate: true
end
