module MessagesHelper
  # A tool's words while it works and once it has, and its glyph.
  TOOLS = {
    "bank_overview" => [ "Pulling the bank overview", "Pulled the bank overview", :landmark ],
    "search_customers" => [ "Searching customers", "Searched customers", :search ],
    "customer_profile" => [ "Opening a customer profile", "Opened a customer profile", :"user-round" ],
    "transactions" => [ "Listing transactions", "Listed transactions", :"arrow-left-right" ],
    "aggregate" => [ "Aggregating", "Aggregated", :sigma ],
    "loans" => [ "Listing loans", "Listed loans", :"hand-coins" ],
    "merchants" => [ "Ranking merchants", "Ranked merchants", :store ],
    "branches" => [ "Listing branches", "Listed branches", :"map-pin" ],
    "render_surface" => [ "Composing a surface", "Composed a surface", :"layout-dashboard" ],
    "update_surface" => [ "Updating a surface", "Updated a surface", :"pencil-line" ],
    "remove_surface" => [ "Removing a surface", "Removed a surface", :"trash-2" ]
  }.freeze

  ARGUMENT_HINTS = %w[query customer_id metric group_by surface_id title city].freeze
  # A trace step's look by the state of its call; a finished step has none.
  STEP_STATUSES = { running: :running, failed: :error, stopped: :pending }.freeze

  # "Aggregated · transaction_volume by month": the step's words say how
  # the call stands, which is what assistive tech reads.
  #
  # @param step [Workspace::Trace::Step]
  def trace_step_title(step)
    working, done, = TOOLS.fetch(step.name) { [ "Running #{step.name.humanize.downcase}", "Ran #{step.name.humanize.downcase}" ] }
    label = case step.state
    when :running then working
    when :failed then "#{working} failed"
    when :stopped then "#{working} was stopped"
    else done
    end
    hint = step_hint(step)
    hint.present? ? "#{label} · #{CGI.unescapeHTML(hint.to_s)}" : label
  end

  def trace_step_icon(step)
    TOOLS.dig(step.name, 2) || :wrench
  end

  def trace_step_status(step)
    STEP_STATUSES[step.state]
  end

  # The short outcome of a step: what the tool said came back.
  def trace_step_description(step)
    result = step.answer
    return step.result&.content.to_s.truncate(60).presence if result.nil?
    return result["error"].to_s.truncate(80) if result["error"]

    if result.key?("ok")
      result["ok"] ? "Ready#{" with warnings" if result["warnings"]}" : Array(result["errors"]).first.to_s.truncate(80)
    elsif result["returned"]
      "#{pluralize(result["returned"], "row")}#{" of #{number_with_delimiter(result["total_matches"])}" if result["total_matches"]}"
    elsif result["rows"]
      pluralize(Array(result["rows"]).size, "group")
    elsif result.key?("total")
      "One total"
    end
  end

  # "[ui action] view_transactions on customer-x: {...}" => "View transactions"
  def action_label(message)
    body = message.content.to_s.delete_prefix(Message::ACTION_PREFIX).strip
    name = body.split(" on ", 2).first.to_s
    name.humanize.presence || "Action"
  end

  private

  def step_hint(step)
    arguments = step.arguments
    case step.name
    when "aggregate" then [ arguments["metric"], arguments["group_by"] && "by #{arguments["group_by"]}" ].compact.join(" ")
    when "render_surface", "update_surface", "remove_surface" then arguments["title"] || arguments["surface_id"]
    else ARGUMENT_HINTS.filter_map { |key| arguments[key] }.first
    end
  end
end
