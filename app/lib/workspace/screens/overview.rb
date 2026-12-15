module Workspace
  module Screens
    # The whole bank at a glance: four totals, the last year's volume by
    # month beside the customers by credit band (two charts of one shape,
    # so the pair stands level), and the accounts by type. Its two charts
    # are what an overview is; the plan decides the totals and the table.
    class Overview < Screen
      def calls
        [ [ "bank_overview", {} ] ]
      end

      def surface(results)
        bank = results.fetch("bank_overview")
        blocks = Blocks.new
        blocks.totals(totals(bank)) if plan.totals || !plan.table
        blocks.beside(
          blocks.chart("volume", title: "Monthly volume, 2025", kind: plan.chart.presence_in(%w[line bar]) || "area",
                                 path: blocks.bind("monthly", from: "bank_overview", at: "monthly_volume_2025"),
                                 x: "month", value: "volume", label: "Volume"),
          blocks.chart("bands", title: "Customers by credit band", kind: "bar",
                                path: blocks.bind("bands", from: "bank_overview", at: "credit_bands"), x: "band", value: "customers",
                                label: "Customers")
        )
        if plan.table
          blocks.table("accounts", path: blocks.bind("accounts", from: "bank_overview", at: "accounts.by_type"), caption: "Accounts by type",
                                   columns: [ { key: "type", label: "Type" },
                                              { key: "accounts", label: "Accounts", align: "end", format: "integer" },
                                              { key: "balance", label: "Balance", align: "end", format: "currency" } ])
        end
        { surface_id: "overview", title: "Bank overview" }.merge(blocks.surface)
      end

      private

      def totals(bank)
        [ { label: "Customers", value: delimited(bank.dig("customers", "count")),
            description: "Average credit score #{bank.dig("customers", "average_credit_score")}" },
          { label: "Balances held", value: compact(bank.dig("accounts", "total_balance"), "currency"),
            description: "#{delimited(bank.dig("accounts", "count"))} accounts" },
          { label: "Loan exposure", value: compact(bank.dig("loans", "exposure"), "currency"),
            description: "#{delimited(bank.dig("loans", "count"))} loans at #{bank.dig("loans", "average_rate")}% on average" },
          { label: "Transaction volume", value: compact(bank.dig("transactions", "volume"), "currency"),
            description: "#{delimited(bank.dig("transactions", "count"))} transactions since 2019" } ]
      end
    end
  end
end
