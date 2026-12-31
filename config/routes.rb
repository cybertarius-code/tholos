Rails.application.routes.draw do
  mount Lookbook::Engine, at: "/lookbook" if Rails.env.development?
  root "homes#index"
  get "dashboard", to: "dashboard#show", as: :dashboard
  # Presupuesto mensual (US-0301): /presupuesto redirige al mes en curso, /presupuesto/2026-11
  resources :budgets, path: "presupuesto", param: :month, only: %i[ index show create update ] do
    resources :lines, only: %i[ create edit update destroy ], path: "partidas", path_names: { edit: "editar" },
      module: :budgets
    resource :copy, only: :create, path: "copia", module: :budgets
  end
  # Informes (US-0305, US-0306): /informes redirige al mes en curso
  get "informes", to: "reports#index", as: :reports
  get "informes/mensual/:month", to: "reports/monthly#show", as: :monthly_report, constraints: { month: /\d{4}-\d{2}/ }
  get "informes/anual/:year", to: "reports/yearly#show", as: :yearly_report, constraints: { year: /\d{4}/ }
  # Metas y huchas (US-0401)
  resources :goals, path: "metas", path_names: { new: "nueva", edit: "editar" } do
    resources :contributions, only: %i[ create destroy ], path: "aportaciones", module: :goals
    resources :tasks, only: %i[ create update destroy ], path: "plan", module: :goals
    resources :milestones, only: %i[ create update destroy ], path: "hitos", module: :goals
  end
  # Lista de deseos (US-0408)
  resources :wishlist_items, path: "deseos", path_names: { new: "nuevo", edit: "editar" }, except: :show do
    resource :image, only: %i[ show destroy ], path: "imagen", module: :wishlist_items
    resource :conversion, only: %i[ new create ], path: "conversion", path_names: { new: "nueva" }, module: :wishlist_items
  end
  # Patrimonio (PRD-F5): el resumen (US-0507) y sus pestañas
  get "patrimonio", to: "net_worth#show", as: :net_worth
  scope "patrimonio" do
    # Snapshots (US-0508): "Registrar patrimonio" y el histórico
    resource :net_worth_capture, path: "registro", controller: "net_worth/captures", only: :create
    resources :net_worth_snapshots, path: "historico", controller: "net_worth/snapshots", path_names: { new: "nuevo" },
      only: %i[ index show new create destroy ] do
      resource :recalculation, path: "recalculo", controller: "net_worth/recalculations", only: :create
    end
    resources :securities, path: "valores", path_names: { new: "nuevo", edit: "editar" } do
      # Precios manuales con fecha (US-0504)
      resources :prices, only: %i[ create destroy ], path: "precios", module: :securities
    end
    # Posiciones (US-0503) y operaciones de compra y venta (US-0502)
    resources :holdings, path: "inversiones", only: %i[ index show update ]
    resources :trades, path: "operaciones", only: %i[ new create edit update destroy ],
      path_names: { new: "nueva", edit: "editar" }
    # Bienes (US-0505). Con otro nombre: asset_path es el helper de Rails para los ficheros
    resources :assets, path: "bienes", as: :net_worth_assets, path_names: { new: "nuevo", edit: "editar" } do
      # Valoraciones con fecha (US-0506)
      resources :valuations, only: %i[ create destroy ], path: "valoraciones", module: :assets
    end
  end
  get "ajustes", to: "settings#show", as: :settings
  resources :accounts, path: "cuentas", path_names: { new: "nueva", edit: "editar" } do
    resource :closure, only: [ :create, :destroy ], path: "cierre", module: :accounts
    resource :adjustment, only: [ :new, :create ], path: "ajuste", path_names: { new: "nuevo" }, module: :accounts
    resources :imports, only: [ :new, :create, :show ], path: "importaciones", path_names: { new: "nueva" }
  end
  resources :transactions, path: "movimientos", except: :show,
    path_names: { new: "nuevo", edit: "editar" } do
    resource :receipt, only: [ :show, :destroy ], path: "recibo", module: :transactions
    resource :duplicate, only: :new, path: "duplicar", path_names: { new: "nuevo" }, module: :transactions
    resource :payment, only: %i[ new create ], path: "pago", path_names: { new: "registrar" }, module: :transactions
  end
  resources :transfers, path: "transferencias", only: %i[ new create edit update destroy ],
    path_names: { new: "nueva", edit: "editar" }
  get "recurrentes/calendario", to: "recurring_payments/calendars#show", as: :recurring_payments_calendar
  get "recurrentes/resumen", to: "recurring_payments/summaries#show", as: :recurring_payments_summary
  # Descartar un candidato a recurrente (US-0609)
  resources :recurring_payments_dismissals, path: "recurrentes/descartes", controller: "recurring_payments/dismissals", only: :create
  resources :recurring_payments, path: "recurrentes", only: %i[ index new create edit update destroy ],
    path_names: { new: "nuevo", edit: "editar" } do
    resource :payment, only: %i[ new create ], path: "pago", path_names: { new: "registrar" }, module: :recurring_payments
    resource :status, only: %i[ edit update ], path: "estado", path_names: { edit: "cambiar" }, module: :recurring_payments
    resources :skips, only: :create, path: "saltos", module: :recurring_payments
  end
  resources :import_rows, only: :update, path: "filas-importadas"
  resources :imports, only: [] do
    resource :commit, only: :create, path: "confirmar", module: :imports
  end
  resources :categories, path: "ajustes/categorias", except: :show, path_names: { new: "nueva", edit: "editar" } do
    scope module: :categories do
      resource :archive, only: [ :create, :destroy ], path: "archivo"
      resource :position, only: :update, path: "posicion"
    end
  end
  # Reglas de categorización (US-0604)
  resources :categorization_rules, path: "ajustes/reglas", except: :show, path_names: { new: "nueva", edit: "editar" } do
    scope module: :categorization_rules do
      resource :position, only: :update, path: "posicion"
      resource :activation, only: %i[ create destroy ], path: "activacion"
      resource :trial, only: :show, path: "prueba"
    end
  end
  # Avisos por email (US-0608) y la baja desde un correo, sin sesión
  resource :settings_notifications, path: "ajustes/avisos", controller: "settings/notifications", only: %i[ show update ]
  resources :unsubscriptions, path: "avisos/baja", param: :token, only: :show do
    post "", action: :create, on: :member
  end
  # Verificación en dos pasos (US-0709)
  resource :settings_two_factor, path: "ajustes/dos-pasos", controller: "settings/two_factors", only: %i[ show create destroy ]
  resources :homes, only: [ :index, :show ]
  resource :session do
    # El código de los dos pasos, ya con la contraseña correcta (US-0709)
    resource :second_factor, path: "codigo", only: %i[ show create ], module: :sessions
  end
  resources :passwords, param: :token

  namespace :settings do
    resource :password, only: [ :edit, :update ]
    resources :sessions, only: [ :index, :destroy ]
  end
  # Con la base de datos caída responde 503 (US-0708)
  get "up" => "health#show", as: :rails_health_check
  # Errores de producción: 404 para quien no sea el operador (US-0708)
  constraints(OperatorConstraint) { mount SolidErrors::Engine, at: "/errores" }

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
end
