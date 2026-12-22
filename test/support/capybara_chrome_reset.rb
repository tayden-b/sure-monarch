# frozen_string_literal: true

require "capybara/selenium/driver"

# Chrome 158 rejects the "*" origin Capybara 3.40 uses to clear storage between
# tests, so every system test errors in teardown. Backport of
# https://github.com/teamcapybara/capybara/pull/2868; delete this file once a
# Capybara release includes it.
module CapybaraChromeReset
  def reset!
    @origin_to_clear = @browser && page_origin
    super
  end

  private

    def execute_cdp(cmd, params = {})
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError
      raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

      super("Network.clearBrowserCookies")
      return unless @origin_to_clear && params[:storageTypes].include?("local_storage")

      super(cmd, origin: @origin_to_clear, storageTypes: "local_storage")
    end

    def page_origin
      origin = Addressable::URI.parse(current_url)&.origin
      origin if origin&.start_with?("http")
    rescue Selenium::WebDriver::Error::WebDriverError
      nil # An open alert or closed window; Capybara's own reset handles both.
    end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeReset)
