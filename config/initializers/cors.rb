# frozen_string_literal: true

# Explicit CORS allowlist driven by ALLOWED_ORIGINS (comma-separated).
# Never allows wildcard origins on authenticated endpoints.
allowed_origins = ENV.fetch("ALLOWED_ORIGINS", "").split(",").map(&:strip).reject(&:empty?)

if allowed_origins.any?
  Rails.application.config.middleware.insert_before 0, Rack::Cors do
    allow do
      origins(*allowed_origins)

      resource "*",
        headers: %w[Authorization Content-Type Accept X-Organization-Id],
        methods: %i[get post put patch delete options head],
        expose: %w[Retry-After],
        max_age: 600
    end
  end
end
