# Decides what a question needs before any text model is asked: one request
# to a decision model, which answers typed questions (a choice with its
# confidence and every option's probability, or the probability of a yes)
# in about a fifth of a second and writes nothing. Workspace::Plan reads
# the answers; when they name a prepared screen with enough confidence
# Workspace::FastLane puts it up at once, and anything else is the
# analyst's to answer.
#
#   Triage.judge({ question: "Which merchants take the most money?" })["screen"].choice # => "merchants"
#
# The wording of a question here is the program: change one and run
# `bin/rails triage:eval`, which asks the model every question in
# test/evals and compares the plans.
#
# Jev is TypeSafe's decision model. It is asked through RubyLLM's OpenRouter
# provider, with the key the analyst uses (config/initializers/ruby_llm.rb):
# OpenRouter reports what each decision cost, and that provider records it.
class Triage < RubyLLM::Judge
  MODEL = ENV.fetch("POETRY_IN_MOTION_DECISION_MODEL", "~typesafe/jev-latest")

  METRICS = {
    "transaction_count" => "How many transactions", "transaction_volume" => "Money moved through transactions, in dollars",
    "average_transaction" => "Average size of a transaction", "account_count" => "How many accounts",
    "account_balance" => "Total balance held in accounts", "average_balance" => "Average account balance",
    "customer_count" => "How many customers", "average_credit_score" => "Average credit score",
    "loan_count" => "How many loans", "loan_exposure" => "Total amount lent", "average_loan" => "Average loan size",
    "average_interest_rate" => "Average loan interest rate", "card_count" => "How many cards",
    "none" => "The question does not ask for one of these measures"
  }.freeze

  model MODEL, provider: :openrouter, assume_model_exists: true

  choice :intent, "A bank operations analyst is asked this in a chat beside a workspace of charts and tables. What does the person want?", {
    "show" => "To see figures it names itself, however it wants them drawn: an overview, a dashboard, a summary, a chart, a ranking, a table, a list, a total",
    "explain" => "A reason, an explanation, an opinion or advice: why something happened, whether something is a problem, what to do about it",
    "change" => "A change to a screen already on the workspace, spoken of as it, that table, the chart: remove it, rename it, restyle it, add to it, filter it",
    "follow_up" => "It names no figures of its own and only makes sense after an earlier question: 'and for 2024?', 'now by year', 'make it a pie'",
    "build" => "Something to work with: a form, a filter, inputs, buttons",
    "other" => "Anything else: a greeting, thanks, a question about the assistant"
  }

  choice :screen, "Which prepared screen answers it?", {
    "overview" => "The whole bank at a glance: a dashboard, a summary, the headline numbers",
    "breakdown" => "One measure split by a category or followed over time: volume by month, balances by account type, customers by credit band, loans by year",
    "merchants" => "Merchants ranked by the money or the number of transactions they take",
    "loans" => "A list of individual loans: the largest, the riskiest, the highest rates, the newest",
    "transactions" => "A list of individual transactions: the largest, the latest, those of one account or merchant",
    "customers" => "A list of customers found by a name, a city, a credit band or a credit score",
    "customer_profile" => "Everything about one customer, named by an id that starts with CUS",
    "branches" => "Bank branches and their managers",
    "other" => "None of these: a comparison across several of them, two measures at once, a filter the screens above do not have, or anything else"
  }

  # The prepared screens show the whole bank, a year of it at most.
  choice :scope, "How much of the bank's data does the question cover? Leave the year aside. " \
                 "Splitting everything by a category, or ranking everything, still covers everything.", {
    "everything" => "All of it: shown as totals, split by a category (by credit band, by city, by account type, by month) " \
                    "or ranked, even when only the first rows are wanted (the largest, the riskiest, the newest, the top ten)",
    "one_thing" => "One named customer, merchant, account or branch, or an id such as CUS123 or MER123",
    "a_part" => "Only the part that meets a condition it states: customers in London, loans over $400,000, " \
                "savings accounts only, customers with poor credit"
  }

  # A ranked list reads as a part of the bank as easily as the whole of it
  # ("the riskiest large loans"), so what a list must not have is asked
  # outright: a value its rows are held to.
  probability :filter, "Does the question hold the rows to a particular place, person, company, category or amount that it names?", {
    "yes" => "It names one: in London, for Ada Lovelace, at Turing Grocers, over $400,000, above 12%, savings accounts only, " \
             "with poor credit, grocery stores",
    "no" => "It names none. Superlatives (largest, large, riskiest, highest, top, best, newest) name none, and neither does " \
            "a number of rows (top ten), a year, a chart, or a category to split by (by credit band, per city)"
  }

  choice :metric, "Which measure does the question ask about?", METRICS

  choice :group_by, "How should the measure be split?", {
    "month" => "By month, a trend over time", "year" => "By year", "account_type" => "By account type (Business, Checking, Savings)",
    "card_type" => "By card type (Credit, Debit)", "customer_city" => "By the customer's city", "merchant" => "By merchant",
    "merchant_city" => "By the merchant's city", "credit_band" => "By credit band (Excellent to Very poor)",
    "none" => "No split: one total, or the question is not about a measure"
  }

  choice :period, "Which period does the question name? The data runs from 2019 through 2025, and 2025 is the current year.", {
    "all" => "No period named, or all time", "2025" => "2025, this year, the last year of data", "2024" => "2024, last year",
    "2023" => "2023", "2022" => "2022", "2021" => "2021", "2020" => "2020", "2019" => "2019",
    "other" => "Another span: a quarter, a month, a range of years, the last few months"
  }

  choice :loan_order, "If the question is about a list of loans, which come first?", {
    "largest" => "The biggest loans", "highest_rate" => "The highest interest rates",
    "risky" => "The riskiest: large loans at high rates or to borrowers with poor credit",
    "newest" => "The most recent", "none" => "Not about a list of loans, or no order named"
  }

  # The layout is decided too: the same kind of question lands on a
  # different screen when it asks for one.
  choice :chart, "Which chart shows the answer best? When the question names a kind of chart, choose that one.", {
    "area" => "A filled area: one measure followed over months or years",
    "line" => "A line: asked for as a line, or a trend where the exact path matters",
    "bar" => "Bars: categories compared, or things ranked",
    "donut" => "A donut: shares of a whole across a handful of categories",
    "pie" => "A pie: only when the question says pie",
    "none" => "No chart: the question asks for a table, a list, or the numbers only"
  }

  probability :table, "Should the rows be listed in a table as well?", {
    "yes" => "It asks for a list, a table, the details or the exact figures, or says nothing about how to show it",
    "no" => "It asks for a chart only, a picture only, or just the headline numbers"
  }

  probability :totals, "Should headline totals stand above the rest?", {
    "yes" => "It asks for an overview, a summary or totals, or says nothing about how to show it",
    "no" => "It asks for one thing only: just the chart, just the table, only the list"
  }

  choice :rows, "How many rows does the question ask for?", {
    "3" => "Three, a top three", "5" => "Five, a top five", "10" => "Ten, a top ten", "15" => "Fifteen", "20" => "Twenty",
    "25" => "Twenty-five", "50" => "Fifty", "unsaid" => "No number of rows is named"
  }
end
