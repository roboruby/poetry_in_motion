# The bank at a glance: totals, mix, credit distribution, and the monthly
# transaction volume for the last year of data.
class BankOverviewTool < ApplicationTool
  description "Bank-wide totals: customers, accounts by type with balances, cards, loans, transactions, " \
              "credit score distribution, and monthly transaction volume for 2025. Call this first for any overview or dashboard."

  # One statement a table: each total is read beside its neighbours.
  def execute
    by_type = accounts_by_type
    by_score = Customer.group(:credit_score).count
    customers = by_score.values.sum
    scored = by_score.except(nil)
    cards_by_type = Card.group(:card_type).count
    loans, exposure, average_loan, average_rate = Loan.pick(Arel.star.count, Loan.arel_table[:loan_amount].sum,
                                                            Loan.arel_table[:loan_amount].average, Loan.arel_table[:interest_rate].average)
    transactions, volume, average = Transaction.pick(Arel.star.count, Transaction.arel_table[:amount_usd].sum,
                                                     Transaction.arel_table[:amount_usd].average)
    ok(
      as_of: date_of(DATA_END),
      data_range: { from: date_of(DATA_START), to: date_of(DATA_END) },
      customers: { count: customers, average_credit_score: average_score(scored), cities: Customer.distinct.count(:city) },
      accounts: { count: by_type.sum { |row| row[:accounts] }, total_balance: money(by_type.sum { |row| row[:balance] }), by_type: by_type },
      cards: { count: cards_by_type.values.sum, by_type: cards_by_type,
               expired: Card.expired(DATA_END).count, active: Card.active(DATA_END).count },
      loans: { count: loans, exposure: money(exposure), average_amount: money(average_loan), average_rate: average_rate.to_f.round(2) },
      transactions: { count: transactions, volume: money(volume), average: money(average) },
      merchants: Merchant.count,
      branches: Branch.count,
      credit_bands: credit_bands(by_score, customers),
      monthly_volume_2025: monthly_volume(2025)
    )
  end

  private

  def accounts_by_type
    Account.group(:account_type)
           .pluck(:account_type, Arel.sql("COUNT(*)"), Arel.sql("ROUND(SUM(balance_usd), 2)"))
           .map { |type, count, balance| { type: type, accounts: count, balance: balance.to_f } }
  end

  # The customers are counted once, by score; the average and the bands are
  # both sums over those few hundred rows.
  def average_score(by_score)
    scored = by_score.values.sum
    scored.zero? ? 0.0 : (by_score.sum { |score, count| score * count }.to_f / scored).round(1)
  end

  def credit_bands(by_score, total)
    Customer::CREDIT_BANDS.map do |name, range|
      count = by_score.sum { |score, customers| score && range.cover?(score) ? customers : 0 }
      { band: name, customers: count, share: total.zero? ? 0 : (count * 100.0 / total).round(2) }
    end
  end

  def monthly_volume(year)
    from = Time.utc(year)
    month = Arel.sql("substr(transaction_date, 1, 7)")
    Transaction.between(from, from.end_of_year)
               .group(month)
               .pluck(month, Arel.sql("COUNT(*)"), Arel.sql("ROUND(SUM(amount_usd), 2)"))
               .sort_by(&:first)
               .map { |key, count, volume| { month: key, transactions: count, volume: volume.to_f } }
  end
end
