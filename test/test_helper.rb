ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    set_fixture_class ruby_llm_models: RubyLLM::ActiveRecord::Model
    fixtures :all

    # No test reaches the decision model: the fast lane is off unless a
    # test turns it on and scripts the judgment.
    setup { Workspace::FastLane.enabled = false }

    # One answer of the decision model, and all of them with the model's
    # name: what Triage.judge returns, as far as the app reads it.
    ScriptedAnswer = Struct.new(:choice, :confidence, :probabilities, :probability)
    ScriptedJudgment = Struct.new(:answers, :model) do
      def [](name) = answers[name.to_s]
    end

    # The decision model's answers to Triage's questions, scripted. Each is
    # a choice it was sure of, a choice with how sure it was (["show", 0.6]),
    # every choice's probability ({ "everything" => 0.5, "a_part" => 0.5 })
    # or, for a yes-or-no question, the probability of yes. Left to itself
    # the judgment is a plain question for the merchants screen.
    def judgment(**answers)
      answers = { intent: "show", screen: "merchants", scope: "everything", filter: 0.05, metric: "none", group_by: "none", period: "all",
                  loan_order: "none", chart: "bar", table: 0.9, totals: 0.9, rows: "unsaid" }.merge(answers)
      ScriptedJudgment.new(answers.to_h do |name, answer|
        scripted = case answer
        when Float then ScriptedAnswer.new(nil, nil, nil, answer)
        when Hash then ScriptedAnswer.new(*answer.max_by(&:last), answer.stringify_keys)
        else
          choice, confidence = *Array(answer), 0.95
          ScriptedAnswer.new(choice, confidence, { choice.to_s => confidence })
        end
        [ name.to_s, scripted ]
      end, "typesafe/jev-test")
    end

    # A workspace with one surface: a bound city field and a button that
    # sends an event with that field's value.
    def compose_filter_surface(chat)
      Workspace::Composer.new(chat).render(
        surface_id: "customer-filter", title: "Filter customers",
        components: [
          { "id" => "root", "component" => "Column", "children" => %w[city go] },
          { "id" => "city", "component" => "TextField", "label" => "City", "value" => { "@path" => "/city" },
            "checks" => [ { "condition" => { "@call" => "required", "args" => { "value" => { "@path" => "/city" } } }, "message" => "City is required" } ] },
          { "id" => "go", "component" => "Button", "variant" => "primary", "child" => "go_label",
            "action" => { "event" => { "name" => "filter_customers", "context" => { "city" => { "@path" => "/city" } } } } },
          { "id" => "go_label", "component" => "Text", "text" => "Filter" }
        ],
        data: { "city" => "" }
      )
    end
  end
end
