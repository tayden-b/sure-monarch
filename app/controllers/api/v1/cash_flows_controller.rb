class Api::V1::CashFlowsController < Api::V1::BaseController
  include Api::V1::DateRangeable
  include Pagy::Backend

  UUID = /\A\h{8}(-\h{4}){3}-\h{12}\z/

  before_action -> { authorize_scope!(:read) }

  def show
    response.headers["Cache-Control"] = "private, no-store"
    today = Date.current
    statement = IncomeStatement.new(current_resource_owner.family, user: current_resource_owner)
    if params[:include] && params[:view]
      return invalid_query("invalid_view", "include and view cannot be combined")
    end
    unless [ nil, "sankey" ].include?(params[:include]) && [ nil, "sankey" ].include?(params[:view])
      return invalid_query("invalid_view", "include and view support only sankey")
    end
    if params[:start_date] || params[:end_date]
      start_date, end_date = parse_date(params[:start_date]), parse_date(params[:end_date])
      unless params[:view] == "sankey" && params[:month].nil? && start_date && end_date && start_date <= end_date
        return invalid_query("invalid_period", "Date ranges require view=sankey, both ISO dates in order, and no month")
      end
      period = Period.custom(start_date: start_date, end_date: end_date)
    else
      month = params[:month].nil? ? today.beginning_of_month : parse_date(params[:month])
      unless month && month.day == 1 && month <= today
        return invalid_query("invalid_month", "month must be a non-future ISO first day (YYYY-MM-01)")
      end
      period = Period.custom(start_date: month, end_date: [ month.end_of_month, today ].min)
    end

    if params[:view] == "sankey"
      # Arbitrary graph ranges must not allocate a daily comparison series.
      render json: IncomeStatement::CashFlowGraph.new(statement, period: period, as_of: today)
    else
      render json: IncomeStatement::CashFlow.new(statement, month: month, as_of: today, include_sankey: params[:include] == "sankey")
    end
  end

  # GET /api/v1/cash_flow/merchants?start_date=YYYY-MM-DD&end_date=YYYY-MM-DD
  # Spending grouped by merchant, largest first.
  def merchants
    period = custom_period_from_params
    return unless period

    response.headers["Cache-Control"] = "private, no-store"
    family = current_resource_owner.family
    totals = IncomeStatement.new(family, user: current_resource_owner).merchant_totals(period: period)

    render json: {
      currency: family.currency,
      period: { start_date: period.start_date.iso8601, end_date: period.end_date.iso8601 },
      merchants: totals.map { |row| { name: row.merchant_name, total: row.total.to_d.to_s("F"), transactions_count: row.transactions_count } }
    }
  end

  # GET /api/v1/cash_flow/transactions?start_date=YYYY-MM-DD&end_date=YYYY-MM-DD&categories=<id>,uncategorized,invested
  # The transactions that make up parts of the Sankey graph, newest first.
  def transactions
    period = custom_period_from_params
    return unless period

    parts = params[:categories].is_a?(String) ? params[:categories].split(",").uniq : []
    category_ids = parts.grep(UUID)
    if parts.empty? || (parts - category_ids - %w[uncategorized invested]).any?
      return invalid_query("invalid_categories", "categories must list category ids, uncategorized or invested, separated by commas")
    end

    response.headers["Cache-Control"] = "private, no-store"
    matches = IncomeStatement.new(current_resource_owner.family, user: current_resource_owner).cash_flow_transactions(
      period: period, category_ids: category_ids, uncategorized: parts.include?("uncategorized"), invested: parts.include?("invested")
    )
    @per_page = safe_per_page_param
    @pagy, @transactions = pagy(
      matches.joins(:entry).includes(
        { entry: :account }, :category, :merchant, :tags,
        transfer_as_outflow: { inflow_transaction: { entry: :account } },
        transfer_as_inflow: { outflow_transaction: { entry: :account } }
      ).reverse_chronological,
      page: safe_page_param, limit: @per_page
    )
  end

  private
    def invalid_query(error, message)
      render json: { error: error, message: message }, status: :unprocessable_entity
    end

    def parse_date(value)
      return unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      date = Date.iso8601(value)
      date if date.year.positive?
    rescue Date::Error
      nil
    end
end
