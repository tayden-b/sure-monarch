# frozen_string_literal: true

json.id holding.id
json.date holding.date
json.qty holding.qty
json.price Money.new(holding.price, holding.currency).format
json.price_amount holding.price.to_s
json.amount holding.amount_money.format
json.amount_cents((holding.amount_money.amount * holding.amount_money.currency.minor_unit_conversion).round(0).to_i)
json.currency holding.currency
json.cost_basis_source holding.cost_basis_source
# What one share cost, unrounded, only when its source is recorded. avg_cost
# below also estimates from whichever purchases were imported.
json.cost_basis_amount((holding.cost_basis_source.present? && (holding.cost_basis_locked? || holding.cost_basis&.positive?)) ? holding.cost_basis.to_s : nil)

json.account do
  json.id holding.account.id
  json.name holding.account.name
  json.account_type holding.account.accountable_type.underscore
end

json.security do
  json.id holding.security.id
  json.ticker holding.security.ticker
  json.name holding.security.name
  json.kind holding.security.kind
end

avg = holding.avg_cost
json.avg_cost avg ? avg.format : nil

json.created_at holding.created_at.iso8601
json.updated_at holding.updated_at.iso8601
