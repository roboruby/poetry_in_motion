module Workspace
  module Screens
    # Merchants ranked by the money they take, or by their number of
    # transactions when that was asked.
    class Merchants < Screen
      def calls
        [ [ "merchants", { order: by_count? ? "count" : "volume", limit: plan.rows || 10 }.merge(window) ] ]
      end

      def surface(results)
        rows = results.fetch("merchants").fetch("rows")
        blocks = Blocks.new
        path = blocks.bind("rows", from: "merchants")
        blocks.totals(totals(rows)) if plan.totals && rows.any?
        unless plan.chart == "none"
          kind = chart_kind(rows, default: "bar").then { |chosen| round?(chosen) ? chosen : "bar" }
          chart = blocks.chart("chart", title: title, kind: kind, path: path, x: "name", value: measure,
                                        label: by_count? ? "Transactions" : "Volume", horizontal: true,
                                        height: (rows.size * 28 + 60 if rows.size > 10))
        end
        table = blocks.table("table", path: path, columns: columns(narrow: round?(kind))) if table?
        blocks.beside(chart, table) if round?(kind)
        { surface_id: [ "top-merchants", ("by-count" if by_count?), plan.period ].compact.join("-"), title: title }.merge(blocks.surface)
      end

      private

      COLUMNS = [ { key: "name", label: "Merchant" }, { key: "city", label: "City" },
                  { key: "transactions", label: "Transactions", align: "end", format: "integer" },
                  { key: "volume", label: "Volume", align: "end", format: "currency" } ].freeze

      # Beside a round chart the table has half the width, which four
      # columns never fit: it keeps the name and what was measured.
      def columns(narrow:)
        narrow ? COLUMNS.select { |column| [ "name", measure ].include?(column[:key]) } : COLUMNS
      end

      def by_count? = plan.metric == "transaction_count"

      def measure = by_count? ? "transactions" : "volume"

      def title
        "Top merchants by #{by_count? ? "transactions" : "volume"}#{in_period}"
      end

      def totals(rows)
        first = rows.first
        last = rows.last
        [ { label: "Top merchant", value: figure(first), description: "#{first["name"]}, #{first["city"]}" },
          { label: "Number #{rows.size}", value: figure(last), description: "#{last["name"]}, #{last["city"]}" },
          { label: "Top #{rows.size} together", value: by_count? ? delimited(rows.sum { |row| row["transactions"].to_i }) : compact(rows.sum { |row| row["volume"].to_f }, "currency"),
            description: by_count? ? compact(rows.sum { |row| row["volume"].to_f }, "currency") : "#{delimited(rows.sum { |row| row["transactions"].to_i })} transactions" } ]
      end

      def figure(row)
        by_count? ? delimited(row["transactions"]) : compact(row["volume"], "currency")
      end
    end
  end
end
