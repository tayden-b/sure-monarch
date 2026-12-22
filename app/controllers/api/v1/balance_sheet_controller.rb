# frozen_string_literal: true

# Returns the family's balance sheet data (net worth, assets, liabilities)
# with all monetary values converted to the family's primary currency.
class Api::V1::BalanceSheetController < Api::V1::BaseController
  include Api::V1::DateRangeable

  before_action :ensure_read_scope

  # GET /api/v1/balance_sheet
  # Returns net worth, total assets, and total liabilities as Money objects.
  def show
    family = current_resource_owner.family
    balance_sheet = family.balance_sheet

    render json: {
      currency: family.currency,
      net_worth: balance_sheet.net_worth_money.as_json,
      assets: balance_sheet.assets.total_money.as_json,
      liabilities: balance_sheet.liabilities.total_money.as_json
    }
  end

  # GET /api/v1/balance_sheet/history?start_date=YYYY-MM-DD&end_date=YYYY-MM-DD
  # Net worth over time, from the same series that draws the dashboard chart.
  def history
    period = custom_period_from_params
    return unless period

    series = current_resource_owner.family.balance_sheet.net_worth_series(period: period)

    render json: {
      currency: current_resource_owner.family.currency,
      period: { start_date: period.start_date.iso8601, end_date: period.end_date.iso8601 },
      interval: series.interval,
      values: series.values.map { |value| { date: value.date.iso8601, amount: value.value.amount.to_s } }
    }
  end

  private

    def ensure_read_scope
      authorize_scope!(:read)
    end
end
