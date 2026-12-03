module RecurringPaymentsHelper
  # Cuentas abiertas; al editar, también las del pago aunque estén cerradas
  def recurring_payment_account_options(recurring_payment)
    keep = [ recurring_payment.account_id, recurring_payment.to_account_id ]
    accounts = Current.household.accounts.ordered.to_a.select { |account| account.open? || keep.include?(account.id) }
    [ [ t("recurring_payments.form.choose_account"), "" ] ] +
      accounts.map { |account| [ "#{account.name} (#{account.currency})", account.id ] }
  end

  # Mismo <select> por grupos que el de movimientos, filtrado por tipo con data-kind
  def recurring_payment_category_options(recurring_payment)
    categories = Current.household.categories.ordered.to_a
    visible = categories.select { |category| !category.archived? || category.id == recurring_payment.category_id }
    children = visible.reject(&:root?).group_by(&:parent_id)

    groups = visible.select(&:root?).map do |root|
      options = [ root, *children.fetch(root.id, []) ].map do |category|
        label = category.root? ? t("transactions.form.category_general", name: category.name) : category.name
        tag.option(label, value: category.id, selected: category.id == recurring_payment.category_id)
      end
      tag.optgroup(safe_join(options), label: root.name, data: { kind: root.kind })
    end

    safe_join([ tag.option(t("recurring_payments.form.no_category"), value: ""), *groups ])
  end

  def recurring_payment_frequency_options
    RecurringPayment::FREQUENCIES.keys.map { |key| [ t("recurring_payments.frequencies.#{key}"), key ] }
  end

  def recurring_payment_kind_options
    [ [ t("recurring_payments.form.no_kind"), "" ] ] +
      RecurringPayment::KINDS.map { |kind| [ t("recurring_payments.kinds.#{kind}"), kind ] }
  end

  def recurring_payment_priority_options
    [ [ t("recurring_payments.form.no_priority"), "" ] ] +
      RecurringPayment::PRIORITIES.map { |priority| [ t("recurring_payments.priorities.#{priority}"), priority ] }
  end

  # "Cada mes" (el formulario solo ofrece las frecuencias de la lista)
  def recurring_payment_frequency_label(recurring_payment)
    key = recurring_payment.frequency
    key ? t("recurring_payments.frequencies.#{key}") : "—"
  end

  # La cuenta, o "Origen → Destino" en las transferencias
  def recurring_payment_accounts_label(recurring_payment)
    return recurring_payment.account.name unless recurring_payment.transfer?

    t("recurring_payments.index.transfer_to", from: recurring_payment.account.name, to: recurring_payment.to_account.name)
  end
end
