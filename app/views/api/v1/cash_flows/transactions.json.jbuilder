# frozen_string_literal: true

json.transactions @transactions do |transaction|
  json.partial! "api/v1/transactions/transaction", transaction: transaction
end

json.pagination do
  json.page @pagy.page
  json.per_page @per_page
  json.total_count @pagy.count
  json.total_pages @pagy.pages
end
