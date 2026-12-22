# Recent prices for a fixed set of market benchmarks and well-known stocks,
# whether or not anyone here owns them.
#
# RefreshMarketQuotesJob fills this from the price provider Sure already uses.
# Reading never contacts the provider, which rate-limits freely: the last good
# prices stay available, each with the time it was fetched. Requests carry these
# public symbols only.
class MarketQuotes
  Instrument = Data.define(:symbol, :name, :kind, :provider_symbol)

  INSTRUMENTS = [
    Instrument.new(symbol: "VOO", name: "Vanguard S&P 500 ETF", kind: "fund", provider_symbol: "VOO"),
    # The index itself, in points. Its caret has to be escaped in the provider's URL.
    Instrument.new(symbol: "^DJI", name: "Dow Jones Industrial Average", kind: "index", provider_symbol: "%5EDJI"),
    Instrument.new(symbol: "GOOGL", name: "Alphabet (Google)", kind: "stock", provider_symbol: "GOOGL"),
    Instrument.new(symbol: "AMZN", name: "Amazon", kind: "stock", provider_symbol: "AMZN"),
    Instrument.new(symbol: "NVDA", name: "NVIDIA", kind: "stock", provider_symbol: "NVDA")
  ].freeze

  SOURCE = "Yahoo Finance".freeze
  CACHE_KEY = "market_quotes/v1".freeze
  # Two weeks always holds a close from a week before the latest one, holidays included.
  HISTORY_DAYS = 14

  class << self
    # [{ symbol:, name:, kind:, currency:, fetched_at:, closes: [{ date:, price: }] }]
    # The last close is the current price while the market is open. `closes` is
    # empty when no price has been fetched yet.
    def all
      stored = read
      INSTRUMENTS.map do |instrument|
        { symbol: instrument.symbol, name: instrument.name, kind: instrument.kind, currency: nil, fetched_at: nil, closes: [] }
          .merge(stored[instrument.symbol] || {})
      end
    end

    def empty?
      read.empty?
    end

    # Fetches every instrument; one that fails keeps its previous prices.
    def refresh!
      return unless provider

      fresh = INSTRUMENTS.filter_map do |instrument|
        response = provider.fetch_security_prices(
          symbol: instrument.provider_symbol,
          start_date: HISTORY_DAYS.days.ago.to_date,
          end_date: Date.current
        )
        next if !response.success? || response.data.blank?

        [ instrument.symbol, {
          currency: response.data.last.currency,
          fetched_at: Time.current.iso8601,
          closes: response.data.map { |price| { date: price.date.iso8601, price: price.price.to_s } }
        } ]
      end.to_h

      Rails.cache.write(CACHE_KEY, read.merge(fresh)) if fresh.any?
    end

    private
      def read
        Rails.cache.read(CACHE_KEY) || {}
      end

      def provider
        Security.provider_for("yahoo_finance")
      end
  end
end
