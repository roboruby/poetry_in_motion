require "test_helper"

# The request options that decide whether a large screen arrives whole. The
# model's thinking is counted against the reply's output limit: with 16,000
# tokens and thinking left to the model, a screen it worked out row by row
# spent 15,000 of them thinking and its tool call was cut off before the
# JSON closed.
class AnalystTest < ActiveSupport::TestCase
  setup do
    @analyst = Analyst.find(Analyst.start.id).to_llm
  end

  test "a reply has room for a large screen beside the thinking" do
    assert_equal 32_000, @analyst.max_output_tokens
  end

  test "the analyst is asked to think lightly" do
    assert_equal({ effort: :low }, @analyst.thinking)
  end
end
