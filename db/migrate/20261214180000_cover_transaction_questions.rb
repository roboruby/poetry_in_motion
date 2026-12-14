# The analyst's questions over transactions lead with one of three things:
# the date, the merchant or the account. Each index here also carries the
# date and the amount, so a count, a sum or a monthly series is read from
# the index and the million rows are never visited. They take the place of
# the single-column indexes, whose column each one leads with. A fourth, on
# the amount alone, hands over the largest and the smallest in order.
#
# ANALYZE gives the planner the tables' sizes; without them it joins a
# million transactions to their customers in the slow order.
class CoverTransactionQuestions < ActiveRecord::Migration[8.1]
  def change
    add_index :transactions, %i[transaction_date amount_usd], name: "index_transactions_on_date_and_amount"
    add_index :transactions, %i[merchant_id transaction_date amount_usd], name: "index_transactions_on_merchant_date_amount"
    add_index :transactions, %i[account_id transaction_date amount_usd], name: "index_transactions_on_account_date_amount"
    add_index :transactions, :amount_usd
    remove_index :transactions, :transaction_date, name: "index_transactions_on_transaction_date"
    remove_index :transactions, :merchant_id, name: "index_transactions_on_merchant_id"
    remove_index :transactions, :account_id, name: "index_transactions_on_account_id"

    reversible do |direction|
      direction.up { execute "ANALYZE" }
    end
  end
end
