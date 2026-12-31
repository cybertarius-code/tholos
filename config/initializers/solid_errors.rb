# Los errores se guardan y se envían por correo sin importes, comercios ni notas (US-0708)
SolidErrors.recorded_message = ->(error:, **) { SafeErrorMessage.call(error) }

# Parar un proceso o un `abort` en una tarea no son errores
SolidErrors.ignored_errors = %w[ SystemExit SignalException Interrupt ]

# Cada error lleva la versión desplegada
Rails.error.add_middleware(->(_error, context:, **) { context.merge(revision: Rails.configuration.x.revision) })

# La gema carga sus asociaciones a su manera, y strict_loading_by_default (desarrollo y test) la rompería
ActiveSupport.on_load(:solid_errors_record) { self.strict_loading_by_default = false }
