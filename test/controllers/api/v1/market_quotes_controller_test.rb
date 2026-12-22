require "test_helper"

class Api::V1::MarketQuotesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    user = users(:family_admin)
    user.api_keys.active.destroy_all
    @auth = ApiKey.create!(user: user, name: "Quotes Read", scopes: [ "read" ],
      display_key: "test_ro_#{SecureRandom.hex(8)}", source: "mobile")
    Redis.new.del("api_rate_limit:#{@auth.id}")
  end

  test "requires authentication" do
    get "/api/v1/market_quotes"
    assert_response :unauthorized
  end

  test "asks for the first prices in the background and answers at once" do
    MarketQuotes.stubs(:empty?).returns(true)
    Rails.cache.stubs(:write).with("market_quotes/first_request", true, has_entry(unless_exist: true)).returns(true)

    assert_enqueued_with(job: RefreshMarketQuotesJob) { get_quotes }
    assert_equal "Yahoo Finance", response.parsed_body["source"]
    assert_equal 5, response.parsed_body["quotes"].size
  end

  test "does not fetch when prices are already stored" do
    MarketQuotes.stubs(:empty?).returns(false)
    assert_no_enqueued_jobs(only: RefreshMarketQuotesJob) { get_quotes }
  end

  private

    def get_quotes
      get "/api/v1/market_quotes", headers: { "X-Api-Key" => @auth.display_key }
      assert_response :success
    end
end
