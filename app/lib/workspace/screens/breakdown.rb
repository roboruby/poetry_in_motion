module Workspace
  module Screens
    # One measure split by a category or followed over time, in one
    # aggregate call: totals read from the groups, a chart, and the groups
    # as a table.
    class Breakdown < Screen
      GROUPS = { "month" => "Month", "year" => "Year", "account_type" => "Account type", "card_type" => "Card type",
                 "customer_city" => "City", "merchant" => "Merchant", "merchant_city" => "Merchant city",
                 "credit_band" => "Credit band" }.freeze
      TIME = %w[month year].freeze
      # A split with many groups shows its largest; one with few shows all.
      MANY = %w[customer_city merchant merchant_city].freeze

      def calls
        [ [ "aggregate", { metric: plan.metric, group_by: plan.group_by, limit: limit }.merge(window) ] ]
      end

      def surface(results)
        answer = results.fetch("aggregate")
        rows = answer.fetch("rows")
        blocks = Blocks.new
        path = blocks.bind("rows", from: "aggregate")
        blocks.totals(totals(rows, answer["groups"].to_i)) if plan.totals && rows.any?
        unless plan.chart == "none"
          kind = chart_kind(rows, default: over_time? ? "area" : "bar")
          sideways = kind == "bar" && !over_time? && rows.size > 6
          chart = blocks.chart("chart", title: title, kind: kind, path: path, x: "key", value: "value", label: label,
                                        horizontal: sideways, height: (rows.size * 28 + 60 if sideways && rows.size > 10))
        end
        if table?
          table = blocks.table("table", path: path, columns: [ { key: "key", label: GROUPS.fetch(plan.group_by) },
                                                               { key: "value", label: label, align: "end", format: format } ])
        end
        blocks.beside(chart, table) if round?(kind)
        { surface_id: [ plan.metric, "by", plan.group_by, plan.period ].compact.join("-").tr("_", "-"), title: title }.merge(blocks.surface)
      end

      private

      def label = METRICS.fetch(plan.metric).first

      def format = METRICS.fetch(plan.metric).last

      def over_time? = TIME.include?(plan.group_by)

      def title
        "#{label} by #{GROUPS.fetch(plan.group_by).downcase}#{in_period}"
      end

      # Every month of the data is eighty-four groups; the tool's ceiling
      # is a hundred.
      def limit
        return plan.group_by == "month" && plan.period.nil? ? 100 : 12 if over_time?

        plan.rows || (MANY.include?(plan.group_by) ? 10 : 12)
      end

      # A sum over the groups is the bank's total only when every group is
      # shown, and an average of averages is no figure at all: the totals
      # are the ones the rows can stand behind.
      def totals(rows, groups)
        highest = rows.max_by { |row| row["value"].to_f }
        lowest = rows.min_by { |row| row["value"].to_f }
        stats = []
        if summable?
          stats << { label: rows.size < groups ? "Top #{rows.size} together" : "Total", value: compact(rows.sum { |row| row["value"].to_f }, format),
                     description: rows.size < groups ? "of #{delimited(groups)} #{GROUPS.fetch(plan.group_by).downcase.pluralize}" : title }
        end
        stats << { label: "Highest", value: compact(highest["value"], format), description: highest["key"].to_s }
        stats << { label: rows.size < groups ? "Lowest shown" : "Lowest", value: compact(lowest["value"], format), description: lowest["key"].to_s }
        stats
      end

      def summable?
        plan.metric.exclude?("average")
      end
    end
  end
end
