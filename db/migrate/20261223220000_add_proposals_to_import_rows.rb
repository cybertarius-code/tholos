# US-0603: la referencia del banco empareja los dos lados de una transferencia
# entre extractos, y una fila puede llegar con su decisión propuesta: ya
# registrado, transferencia o, desde US-0604, una regla.
class AddProposalsToImportRows < ActiveRecord::Migration[8.1]
  def up
    add_column :import_rows, :bank_reference, :string
    replace_check "'none', 'duplicate', 'before_cutoff', 'recorded', 'transfer', 'rule'"
  end

  def down
    # Las propuestas pasan a ser decisiones corrientes: no se pierde ninguna
    execute "UPDATE import_rows SET proposal = 'none' WHERE proposal IN ('recorded', 'transfer', 'rule')"
    replace_check "'none', 'duplicate', 'before_cutoff'"
    remove_column :import_rows, :bank_reference
  end

  private
    def replace_check(values)
      remove_check_constraint :import_rows, name: "import_rows_proposal_check"
      add_check_constraint :import_rows, "proposal IN (#{values})", name: "import_rows_proposal_check"
    end
end
