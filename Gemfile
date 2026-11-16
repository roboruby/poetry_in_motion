source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end

# This branch reads Poetry's core, ui, charts and icons from the checkout
# beside the app: the Composer is on its 0.2.0 branch and not released.
# poetry-agent stays on the release. Its 0.2.0 reads A2UI by version, and
# the surfaces this app writes (a createSurface that carries its components
# and data, with { "path" } bindings) are neither v0.9 nor 1.0 as it reads
# them: they come out empty. Moving the agent gem is a migration of its
# own. Back to the released gems and their floors once a release carries
# the Composer.
poetry_checkout = File.expand_path("../poetry", __dir__)
%w[poetry-core poetry-lucide poetry-ui poetry-charts].each do |name|
  gem name, path: File.join(poetry_checkout, "gems", name)
end
gem "poetry", path: poetry_checkout
gem "poetry-agent", "0.1.13"

gem "ruby_llm", "2.0.0"
gem "commonmarker", "~> 2.10"

gem "dotenv-rails", "~> 3.2", groups: [ :development, :test ]

gem "minitest-mock", "~> 5.27", group: :test
# poetry:check parses ERB with herb (development only)
gem "herb", group: :development
