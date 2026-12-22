# frozen_string_literal: true

# Recent prices for a fixed market watchlist. Not tied to anyone's holdings.
class Api::V1::MarketQuotesController < Api::V1::BaseController
  before_action :ensure_read_scope

  # GET /api/v1/market_quotes
  def index
    request_first_prices if MarketQuotes.empty?

    render json: { source: MarketQuotes::SOURCE, quotes: MarketQuotes.all }
  end

  private

    # A new server would otherwise show nothing until the next scheduled run.
    def request_first_prices
      requested = Rails.cache.write("market_quotes/first_request", true, expires_in: 15.minutes, unless_exist: true)
      RefreshMarketQuotesJob.perform_later if requested
    end
end
