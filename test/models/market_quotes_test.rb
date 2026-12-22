require "test_helper"

class MarketQuotesTest < ActiveSupport::TestCase
  Response = Struct.new(:data, :success?)

  setup do
    Rails.stubs(:cache).returns(ActiveSupport::Cache::MemoryStore.new)
    @provider = mock
    Security.stubs(:provider_for).with("yahoo_finance").returns(@provider)
  end

  test "lists every instrument, empty, before anything is fetched and without contacting the provider" do
    @provider.expects(:fetch_security_prices).never

    assert MarketQuotes.empty?
    assert_equal %w[VOO ^DJI GOOGL AMZN NVDA], MarketQuotes.all.pluck(:symbol)
    assert MarketQuotes.all.all? { |quote| quote[:closes].empty? && quote[:fetched_at].nil? }
  end

  test "keeps the last good price and its time when an instrument stops answering" do
    travel_to Time.utc(2026, 12, 21, 20) do
      @provider.stubs(:fetch_security_prices).returns(prices(100, 101))
      MarketQuotes.refresh!
    end
    travel_to Time.utc(2026, 12, 22, 20) do
      @provider.stubs(:fetch_security_prices).returns(prices(101, 103))
      @provider.stubs(:fetch_security_prices).with(has_entry(symbol: "NVDA")).returns(Response.new(nil, false))
      MarketQuotes.refresh!
    end

    quotes = MarketQuotes.all.index_by { |quote| quote[:symbol] }
    assert_equal [ "103", "2026-12-22T20:00:00Z" ], [ quotes["VOO"][:closes].last[:price], quotes["VOO"][:fetched_at] ]
    assert_equal [ "101", "2026-12-21T20:00:00Z" ], [ quotes["NVDA"][:closes].last[:price], quotes["NVDA"][:fetched_at] ]
  end

  test "does nothing when the provider is turned off" do
    Security.stubs(:provider_for).with("yahoo_finance").returns(nil)
    MarketQuotes.refresh!
    assert MarketQuotes.empty?
  end

  test "asks the provider for the Dow index with its caret escaped" do
    symbols = []
    @provider.stubs(:fetch_security_prices).with { |args| symbols << args[:symbol] }.returns(prices(1, 2))
    MarketQuotes.refresh!
    assert_includes symbols, "%5EDJI"
    assert URI.parse("https://example.com/v8/finance/chart/#{symbols.second}")
  end

  private

    def prices(*values)
      rows = values.each_with_index.map do |value, index|
        Provider::SecurityConcept::Price.new(symbol: "X", date: Date.new(2026, 12, 20) + index, price: value, currency: "USD", exchange_operating_mic: nil)
      end
      Response.new(rows, true)
    end
end
