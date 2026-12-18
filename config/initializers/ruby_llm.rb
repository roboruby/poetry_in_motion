# The adapter that keeps connections open, keeping them for a conversation:
# left alone it closes one it has not used for five seconds, which is every
# connection by the time the next question is asked. A connection the
# provider closed in the meantime is noticed before a request and opened
# again.
class KeptOpenAdapter < Faraday::Adapter::NetHttpPersistent
  IDLE_SECONDS = 300

  def initialize(app = nil, options = {})
    super { |http| http.idle_timeout = IDLE_SECONDS }
  end
end

RubyLLM.configure do |config|
  # OPENROUTER_API_KEY comes from .env in development and test (dotenv) or the environment.
  # The test suite never reaches the network, but RubyLLM checks the key when
  # a chat is prepared, so tests run with a placeholder unless one is set.
  config.openrouter_api_key = ENV.fetch("OPENROUTER_API_KEY") { Rails.env.test? ? "test-key" : nil }
  config.default_model = ENV.fetch("POETRY_IN_MOTION_MODEL", "anthropic/claude-sonnet-5.5")

  # Jev, the decision model behind Triage, is TypeSafe's. OpenRouter serves
  # it too, at its own path, so the one key reaches both models.
  config.typesafe_api_key = config.openrouter_api_key
  config.typesafe_api_base = "https://openrouter.ai/api"

  # OpenRouter forwards to many vendors; send instructions as a real system role.
  config.openai_use_system_role = true
  config.request_timeout = 180
  # The default adapter opens a new connection for every request, a TCP and
  # TLS handshake each time. This one keeps a pool open: a decision and each
  # round of the analyst start about a fifth of a second sooner.
  config.faraday_adapter = KeptOpenAdapter
  config.logger = Rails.logger
end
