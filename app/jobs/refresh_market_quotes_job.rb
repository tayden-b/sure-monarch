class RefreshMarketQuotesJob < ApplicationJob
  queue_as :scheduled
  sidekiq_options lock: :until_executed, on_conflict: :log

  def perform
    MarketQuotes.refresh!
  end
end
