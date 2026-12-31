module TwoFactorHelper
  # El QR lo dibuja el servidor: el secreto no pasa por ningún servicio externo.
  # Siempre negro sobre blanco y con margen, también en modo oscuro: si no, no se escanea.
  def two_factor_qr(user)
    svg = RQRCode::QRCode.new(user.two_factor_uri).as_svg(module_size: 5, offset: 20, fill: "fff", use_path: true, viewbox: true)
    tag.div(svg.sub(/\A<\?xml.*?\?>/, "").html_safe, role: "img", aria: { label: t("settings.two_factors.show.qr") }, class: "size-56 overflow-hidden rounded-lg border border-line")
  end

  # En grupos de cuatro, para copiarlo a mano
  def in_groups_of_four(text, separator = " ")
    text.scan(/.{1,4}/).join(separator)
  end
end
