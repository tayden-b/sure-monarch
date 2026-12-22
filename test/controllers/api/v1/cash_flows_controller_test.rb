require "test_helper"

class Api::V1::CashFlowsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper
  setup do
    @user = users(:family_admin)
    @user.api_keys.active.destroy_all
    @auth = ApiKey.create!(user: @user, name: "Summary Read", scopes: [ "read" ],
      display_key: "test_ro_#{SecureRandom.hex(8)}", source: "mobile")
    Redis.new.del("api_rate_limit:#{@auth.id}")
  end

  test "requires authentication" do
    get "/api/v1/cash_flow"
    assert_response :unauthorized
  end

  test "supports read and read_write and defaults to family month" do
    @user.family.update!(timezone: "Pacific Time (US & Canada)")
    travel_to Time.utc(2024, 3, 1, 1) do
      %w[read read_write].each do |scope|
        @auth.update!(scopes: [ scope ])
        get "/api/v1/cash_flow", headers: api_headers(@auth)
        assert_response :success
        body = response.parsed_body
        assert_equal "2024-02-01", body["month"]
        assert_equal "2024-02-29", body["as_of"]
        assert_equal "America/Los_Angeles", body["time_zone"]
        assert_equal 29, body.dig("spending_comparison", "current").size
      end
    end
  end

  test "rejects invalid and future periods" do
    [ "2024-02-02", "2024-13-01", "not-a-date", "9999-01-01", "" ].each do |month|
      get "/api/v1/cash_flow", params: { month: month }, headers: api_headers(@auth)
      assert_response :unprocessable_entity
      assert_equal "invalid_month", response.parsed_body["error"]
    end
  end

  test "summary uses the authenticated user's finance account selection" do
    month = Date.new(2024, 2, 1)
    own = @user.family.accounts.create!(name: "Own", owner: @user, currency: "USD", balance: 0, accountable: Depository.new)
    other = @user.family.users.where.not(id: @user.id).first!
    excluded = @user.family.accounts.create!(name: "Read only share", owner: other, currency: "USD", balance: 0, accountable: Depository.new)
    excluded.account_shares.create!(user: @user, permission: "read_only", include_in_finances: false)
    create_transaction(account: own, amount: 12, date: month)
    create_transaction(account: excluded, amount: 900, date: month)
    get "/api/v1/cash_flow", params: { month: month.iso8601, include: "sankey" }, headers: api_headers(@auth)
    assert_response :success
    assert_equal "12.0", response.parsed_body.dig("sankey", "spending")
    assert_equal "12.0", response.parsed_body["spending"]
    assert_equal "12.0", response.parsed_body.dig("spending_comparison", "current_total")
  end

  test "graph is opt-in and date ranges do not calculate daily series" do
    get "/api/v1/cash_flow", headers: api_headers(@auth)
    assert_not response.parsed_body.key?("sankey")
    get "/api/v1/cash_flow", params: { include: "sankey" }, headers: api_headers(@auth)
    assert_response :success
    assert_equal "net_by_category", response.parsed_body.dig("sankey", "basis")
    IncomeStatement.any_instance.expects(:daily_expense_series).never
    get "/api/v1/cash_flow", params: { view: "sankey", start_date: "2000-01-01", end_date: "2024-02-29" }, headers: api_headers(@auth)
    assert_response :success
    assert_equal "2000-01-01", response.parsed_body.dig("period", "start_date")
    assert_not response.parsed_body.key?("spending_comparison")
  end

  test "rejects ambiguous or invalid graph ranges" do
    [ { start_date: "2024-01-01" }, { view: "sankey", start_date: "2024-01-01" },
      { view: "sankey", start_date: "2024-02-30", end_date: "2024-03-01" },
      { view: "sankey", start_date: "2024-02-01", end_date: "2024-01-01" },
      { view: "sankey", month: "2024-01-01", start_date: "2024-01-01", end_date: "2024-01-02" },
      { view: "invalid" }, { include: "invalid" } ].each do |query|
      get "/api/v1/cash_flow", params: query, headers: api_headers(@auth)
      assert_response :unprocessable_entity
    end
  end

  test "rejects conflicting graph modes" do
    [ {}, { month: "2024-01-01" }, { start_date: "2024-01-01", end_date: "2024-01-02" } ].each do |period|
      get "/api/v1/cash_flow", params: period.merge(include: "sankey", view: "sankey"), headers: api_headers(@auth)
      assert_response :unprocessable_entity
      assert_equal "invalid_view", response.parsed_body["error"]
    end
  end

  test "merchants ranks spending in the range and leaves out unshared accounts" do
    date = Date.new(2024, 2, 1)
    own = @user.family.accounts.create!(name: "Own", owner: @user, currency: "USD", balance: 0, accountable: Depository.new)
    other = @user.family.users.where.not(id: @user.id).first!
    excluded = @user.family.accounts.create!(name: "Read only share", owner: other, currency: "USD", balance: 0, accountable: Depository.new)
    excluded.account_shares.create!(user: @user, permission: "read_only", include_in_finances: false)
    small, big = %w[Small Big].map { |name| @user.family.merchants.create!(name: name, type: "FamilyMerchant") }
    create_transaction(account: own, amount: 5, date: date, merchant: small)
    create_transaction(account: own, amount: 20, date: date, merchant: big)
    create_transaction(account: own, amount: 70, date: date - 1.month, merchant: small)
    create_transaction(account: excluded, amount: 900, date: date, merchant: small)

    get "/api/v1/cash_flow/merchants", params: { start_date: "2024-02-01", end_date: "2024-02-29" }, headers: api_headers(@auth)

    assert_response :success
    assert_equal [ [ "Big", 20.0 ], [ "Small", 5.0 ] ], response.parsed_body["merchants"].map { |row| [ row["name"], row["total"].to_f ] }
  end

  test "merchants rejects an invalid range" do
    get "/api/v1/cash_flow/merchants", params: { start_date: "2024-02-02", end_date: "2024-02-01" }, headers: api_headers(@auth)
    assert_response :unprocessable_entity
  end

  test "transactions behind a part of the graph add up to it" do
    date = Date.new(2024, 2, 1)
    family = @user.family
    own = family.accounts.create!(name: "Own", owner: @user, currency: "USD", balance: 0, accountable: Depository.new)
    other = family.users.where.not(id: @user.id).first!
    hidden = family.accounts.create!(name: "Read only share", owner: other, currency: "USD", balance: 0, accountable: Depository.new)
    hidden.account_shares.create!(user: @user, permission: "read_only", include_in_finances: false)
    parent = family.categories.create!(name: "Utilities")
    child = family.categories.create!(name: "Power", parent: parent)
    counted = [ create_transaction(account: own, amount: 50, date: date, category: parent), create_transaction(account: own, amount: -8, date: date, category: parent) ]
    power = create_transaction(account: own, amount: 30, date: date, category: child)
    loose = create_transaction(account: own, amount: 4, date: date)
    create_transaction(account: own, amount: 70, date: date - 1.month, category: parent)
    create_transaction(account: own, amount: 60, date: date, category: parent, kind: "one_time")
    create_transaction(account: own, amount: 90, date: date, category: parent).update!(excluded: true)
    create_transaction(account: hidden, amount: 900, date: date, category: parent)

    assert_equal counted.map(&:entryable_id).sort, cash_flow_transaction_ids(parent.id)
    assert_equal [ power.entryable_id ], cash_flow_transaction_ids(child.id)
    assert_equal [ loose.entryable_id ], cash_flow_transaction_ids("uncategorized")

    all = cash_flow_transaction_ids([ parent.id, child.id ].join(","))
    get "/api/v1/cash_flow", params: { view: "sankey", start_date: "2024-02-01", end_date: "2024-02-29" }, headers: api_headers(@auth)
    node = response.parsed_body.dig("sankey", "nodes").find { |n| n["id"] == "expense_#{parent.id}" }
    assert_equal node["value"].to_d, Entry.where(entryable_id: all).sum(:amount)
  end

  test "transactions lists money moved into investments only when it is not spending" do
    date = Date.new(2024, 2, 1)
    own = @user.family.accounts.create!(name: "Own", owner: @user, currency: "USD", balance: 0, accountable: Depository.new)
    contribution = create_transaction(account: own, amount: 500, date: date, kind: "investment_contribution")

    @user.family.update!(investment_contributions_count_as_expenses: false)
    assert_equal [ contribution.entryable_id ], cash_flow_transaction_ids("invested")
    assert_empty cash_flow_transaction_ids("uncategorized")

    @user.family.update!(investment_contributions_count_as_expenses: true)
    assert_empty cash_flow_transaction_ids("invested")
    assert_equal [ contribution.entryable_id ], cash_flow_transaction_ids("uncategorized")
  end

  test "transactions pages and rejects unknown parts" do
    own = @user.family.accounts.create!(name: "Own", owner: @user, currency: "USD", balance: 0, accountable: Depository.new)
    3.times { |i| create_transaction(account: own, amount: 1, date: Date.new(2024, 2, 1) + i) }
    range = { start_date: "2024-02-01", end_date: "2024-02-29" }
    get "/api/v1/cash_flow/transactions", params: range.merge(categories: "uncategorized", per_page: 2), headers: api_headers(@auth)
    assert_response :success
    assert_equal %w[2024-02-03 2024-02-02], response.parsed_body["transactions"].map { |t| t["date"] }
    assert_equal [ 3, 2 ], response.parsed_body["pagination"].values_at("total_count", "total_pages")

    [ nil, "", "everything", "uncategorized,nope" ].each do |categories|
      get "/api/v1/cash_flow/transactions", params: range.merge(categories: categories), headers: api_headers(@auth)
      assert_response :unprocessable_entity
    end
    get "/api/v1/cash_flow/transactions", params: { categories: "uncategorized" }, headers: api_headers(@auth)
    assert_response :unprocessable_entity
  end

  test "another family's category finds nothing" do
    foreign = families(:empty).categories.create!(name: "Theirs")
    assert_empty cash_flow_transaction_ids(foreign.id)
  end

  test "a browser session cannot authenticate the API" do
    sign_in @user
    get "/api/v1/cash_flow", params: { view: "sankey" }
    assert_response :unauthorized
    get "/api/v1/cash_flow", headers: { "X-Api-Key" => "invalid" }
    assert_response :unauthorized
  end

  test "API credentials keep their own identity during browser impersonation" do
    users(:family_member).family.update!(currency: "JPY")
    @auth.update!(user: users(:empty))
    sign_in users(:sure_support_staff)
    post join_impersonation_sessions_path, params: { impersonation_session_id: impersonation_sessions(:in_progress).id }
    get "/api/v1/cash_flow", params: { view: "sankey" }, headers: api_headers(@auth)
    assert_response :success
    assert_equal users(:empty).family.currency, response.parsed_body["currency"]
  end

  private
    def cash_flow_transaction_ids(categories)
      get "/api/v1/cash_flow/transactions", params: { start_date: "2024-02-01", end_date: "2024-02-29", categories: categories }, headers: api_headers(@auth)
      assert_response :success
      response.parsed_body["transactions"].map { |t| t["id"] }.sort
    end

    def api_headers(auth)
      { "X-Api-Key" => auth.display_key }
    end
end
