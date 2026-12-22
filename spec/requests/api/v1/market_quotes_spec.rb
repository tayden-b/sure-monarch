# frozen_string_literal: true

require 'swagger_helper'

RSpec.describe 'API V1 Market Quotes', type: :request do
  let(:family) do
    Family.create!(
      name: 'API Family',
      currency: 'USD',
      locale: 'en',
      date_format: '%m-%d-%Y'
    )
  end

  let(:user) do
    family.users.create!(
      email: 'api-user@example.com',
      password: 'password123',
      password_confirmation: 'password123'
    )
  end

  let(:api_key) do
    key = ApiKey.generate_secure_key
    ApiKey.create!(
      user: user,
      name: 'API Docs Key',
      key: key,
      scopes: %w[read_write],
      source: 'web'
    )
  end

  let(:'X-Api-Key') { api_key.plain_key }

  path '/api/v1/market_quotes' do
    get 'List market quotes' do
      tags 'Market Quotes'
      description 'Recent daily prices for a fixed watchlist of market benchmarks and well-known stocks. ' \
                  'Prices are refreshed in the background, never by this request.'
      security [ { apiKeyAuth: [] } ]
      produces 'application/json'

      response '200', 'market quotes returned' do
        schema '$ref' => '#/components/schemas/MarketQuoteCollection'

        run_test!
      end

      response '401', 'unauthorized' do
        schema '$ref' => '#/components/schemas/ErrorResponse'

        let(:'X-Api-Key') { 'invalid-key' }

        run_test!
      end
    end
  end
end
