source "https://rubygems.org"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]

# Recibos en Cloudflare R2, que habla S3 (ADR-0016)
gem "aws-sdk-s3", "~> 1.250", require: false
gem "bcrypt", "~> 3.1.7"
gem "bootsnap", require: false
gem "csv_importer", github: "cybertarius-code/csv_importer", tag: "v0.2.0"
gem "image_processing", "~> 2.3"
gem "importmap-rails"
gem "money-rails"
gem "pagy", "~> 43.9"
gem "pg", "~> 1.7"
gem "propshaft"
gem "puma", ">= 5.0"
gem "rails", "~> 8.1.3", ">= 8.1.3.1"
gem "rails-i18n", ">= 8.1"
gem "rails-html-sanitizer", "~> 1.7.2"
# Verificación en dos pasos (US-0709): los códigos y el QR
gem "rotp", "~> 6.3"
gem "rqrcode", "~> 3.1"
gem "ruby-vips", "~> 2.3", require: false
gem "solid_cable"
gem "solid_cache"
# Errores en PostgreSQL y por correo (US-0708)
gem "solid_errors", "~> 0.12"
gem "solid_queue"
gem "stimulus-rails"
gem "tailwindcss-rails"
gem "turbo-rails"
gem "tzinfo-data", platforms: %i[ windows jruby ]
gem "view_component", ">= 4.23"

group :development do
  gem "lookbook", ">= 2.3.15"
  gem "web-console"
end

group :test do
  gem "capybara", "~> 3.40"
  gem "rubocop-rspec", "~> 3.11"
  gem "selenium-webdriver", "~> 4.55"
end

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "factory_bot_rails", "~> 6.5"
  gem "i18n-tasks", "~> 1.3", require: false
  gem "rspec-rails", "~> 8.1"
  gem "rubocop-rails-omakase", require: false
end

gem "rack", "= 3.2.9"
