# Piezas comunes de la tarjeta de vencimientos y del calendario (US-0202)
module UpcomingPaymentsHelper
  # "vencido hace 2 días", "vence hoy", "vence mañana", "vence en 3 días"
  def upcoming_due_label(item)
    days = item.days_until
    if days.negative? then t("recurring_payments.upcoming.due.overdue", count: -days)
    elsif days.zero? then t("recurring_payments.upcoming.due.today")
    elsif days == 1 then t("recurring_payments.upcoming.due.tomorrow")
    else t("recurring_payments.upcoming.due.future", count: days)
    end
  end

  # "Corriente → Ahorro" en las transferencias; si no, la categoría o la cuenta
  def upcoming_detail_label(item)
    payment = item.recurring_payment
    return recurring_payment_accounts_label(payment) if payment.transfer?
    return "#{payment.category.emoji} #{payment.category.name}".strip if payment.category

    payment.account.name
  end

  # Importe con color de gasto o ingreso; la transferencia, neutra
  def upcoming_amount(item)
    if item.transfer?
      tag.span(MoneyComponent.new(cents: item.amount_cents, currency: item.currency).formatted_amount,
               class: "tabular-nums text-ink dark:text-slate-100")
    else
      tag.span(render(MoneyComponent.new(cents: item.amount_cents, currency: item.currency)), class: "tabular-nums")
    end
  end

  # "Registrar pago" en el modal: el del movimiento programado, o "generar y
  # registrar" si la ocurrencia aún no tiene movimiento
  def upcoming_payment_link(item)
    return unless item.payable?

    href = item.generated? ? new_transaction_payment_path(item.transaction) : new_recurring_payment_payment_path(item.recurring_payment)
    render ButtonComponent.new(variant: :secondary, size: :small, href: href, data: { turbo_frame: "modal" },
                               aria: { label: t("recurring_payments.upcoming.pay_named", name: item.name) })
      .with_content(t("transactions.payments.new.title"))
  end

  # "Saltar" (US-0205), con confirmación: borra el programado si lo hay
  def upcoming_skip_button(item)
    form_with url: recurring_payment_skips_path(item.recurring_payment), method: :post, class: "contents",
              data: { turbo_confirm: t("recurring_payments.upcoming.skip_confirm", name: item.name, date: l(item.date, format: :long)) } do
      safe_join([
        hidden_field_tag(:date, item.date.iso8601, id: nil),
        render(ButtonComponent.new(type: "submit", variant: :ghost, size: :small,
                                   aria: { label: t("recurring_payments.upcoming.skip_named", name: item.name, date: l(item.date, format: :short)) })
          .with_content(t("recurring_payments.upcoming.skip")))
      ])
    end
  end
end
