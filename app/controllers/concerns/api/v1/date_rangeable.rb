# frozen_string_literal: true

# Parses the required start_date/end_date pair of a read-only report endpoint.
module Api::V1::DateRangeable
  extend ActiveSupport::Concern

  private
    # Returns a Period, or renders 422 and returns nil.
    def custom_period_from_params
      start_date, end_date = [ params[:start_date], params[:end_date] ].map { |value| parse_iso_date(value) }
      return Period.custom(start_date: start_date, end_date: end_date) if start_date && end_date && start_date <= end_date

      render json: { error: "invalid_period", message: "start_date and end_date must be ISO dates in order" }, status: :unprocessable_entity
      nil
    end

    def parse_iso_date(value)
      return unless value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end
end
