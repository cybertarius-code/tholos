# Content-Security-Policy (TSK-0005): la segunda barrera si se cuela un script en
# una página con datos financieros. Todo sale de la propia aplicación.
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src     :self
    policy.img_src         :self, :data, :blob
    policy.object_src      :none
    policy.script_src      :self
    policy.style_src       :self
    policy.style_src_attr  :unsafe_inline # las barras de progreso llevan su ancho en `style`
    policy.base_uri        :self
    policy.form_action     :self
    policy.frame_ancestors :none
  end

  # La plantilla de Rails usa el id de la sesión, que está vacío en la primera visita:
  # el nonce saldría vacío y el JavaScript del login se bloquearía. Uno por sesión, y no
  # por petición, porque Turbo conserva el documento al navegar.
  config.content_security_policy_nonce_generator = ->(request) { request.session[:csp_nonce] ||= SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[ script-src style-src ]
end
