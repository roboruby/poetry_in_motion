# The bank operations analyst, a RubyLLM agent: the model, the instructions,
# the tools and the request options that turn a chat into a workspace that
# composes Poetry UI, declared once. Analyst.start opens a workspace and
# Analyst.find(id) loads one ready to answer.
class Analyst < RubyLLM::Agent
  MODEL = ENV.fetch("POETRY_IN_MOTION_MODEL", "anthropic/claude-sonnet-5.5")
  PROVIDER = "openrouter".freeze
  # A surface with table rows and chart data is a long tool call.
  MAX_OUTPUT_TOKENS = 16_000
  DATA_TOOLS = [ BankOverviewTool, SearchCustomersTool, CustomerProfileTool, TransactionsTool,
                 AggregateTool, LoansTool, MerchantsTool, BranchesTool ].freeze
  UI_TOOLS = [ RenderSurfaceTool, UpdateSurfaceTool, RemoveSurfaceTool ].freeze

  chat_class Chat
  # A workspace keeps the model it was opened with; this is the model of a
  # new one.
  model MODEL, provider: PROVIDER, assume_model_exists: true

  # app/prompts/analyst/instructions.txt.erb, rendered each time a chat is
  # loaded and never stored: the vocabulary in it follows the code.
  instructions persist: false,
               vocabulary: -> { Workspace::Vocabulary.prompt },
               data_end: -> { ApplicationTool::DATA_END.to_date.iso8601 }

  # A tool works on the workspace it was built for.
  tools { (DATA_TOOLS + UI_TOOLS).map { |tool| tool.new(chat) } }

  headers "HTTP-Referer" => "https://poetryui.com", "X-Title" => "Poetry in Motion"
  max_output_tokens MAX_OUTPUT_TOKENS
  # Every round of a turn sends the instructions and the tools again, some
  # seven thousand tokens that never change: cached, they are read at a
  # tenth of the price and the model starts sooner.
  caching

  # A new workspace.
  #
  # @return [Chat]
  def self.start(title: nil)
    create!(title: title)
  end

  def self.configured?
    RubyLLM.config.openrouter_api_key.present?
  end
end
