module Workspace
  module Screens
    # A list of loans in the order asked for, over totals for every loan
    # the list was drawn from. The riskiest are the large loans at the
    # highest rates.
    class Loans < Screen
      LARGE = 250_000
      ORDERS = {
        "largest" => [ "Largest loans", { order: "largest" } ],
        "highest_rate" => [ "Loans at the highest rates", { order: "highest_rate" } ],
        "newest" => [ "Newest loans", { order: "newest" } ],
        "risky" => [ "Riskiest large loans", { order: "highest_rate", min_amount: LARGE } ]
      }.freeze

      def calls
        [ [ "loans", ORDERS.fetch(plan.order).last.merge(limit: plan.rows || 25).merge(window) ] ]
      end

      def surface(results)
        answer = results.fetch("loans")
        rows = answer.fetch("rows")
        blocks = Blocks.new
        path = blocks.bind("rows", from: "loans")
        blocks.totals(totals(answer.fetch("summary"))) if plan.totals
        if plan.chart == "bar" && rows.any?
          by_rate = plan.order.in?(%w[highest_rate risky])
          blocks.chart("chart", title: by_rate ? "Interest rate by loan" : "Amount by loan", kind: "bar", path: path, x: "id",
                                value: by_rate ? "interest_rate" : "amount", label: by_rate ? "Rate" : "Amount", horizontal: true,
                                height: (rows.size * 28 + 60 if rows.size > 10))
        end
        blocks.table("table", path: path, caption: "#{rows.size} #{title.downcase}",
                              columns: [ { key: "id", label: "Loan" }, { key: "customer", label: "Customer" },
                                         { key: "credit_score", label: "Credit score", align: "end", format: "integer" },
                                         { key: "amount", label: "Amount", align: "end", format: "currency" },
                                         { key: "interest_rate", label: "Rate", align: "end", format: "percent" },
                                         { key: "started", label: "Started", format: "date" } ])
        { surface_id: [ "loans", plan.order.tr("_", "-"), plan.period ].compact.join("-"), title: title }.merge(blocks.surface)
      end

      private

      def title
        "#{ORDERS.fetch(plan.order).first}#{in_period}"
      end

      def totals(summary)
        [ { label: "Loans", value: delimited(summary["count"]),
            description: plan.order == "risky" ? "of #{compact(LARGE, "currency")} or more" : "in the book#{in_period}" },
          { label: "Exposure", value: compact(summary["total"], "currency") },
          { label: "Average loan", value: compact(summary["average"], "currency") },
          { label: "Average rate", value: compact(summary["average_rate"], "percent") } ]
      end
    end
  end
end
