require "test_helper"

class AutoSyncSchedulerTest < ActiveSupport::TestCase
  test "syncs once a day unless an interval is set" do
    ClimateControl.modify(AUTO_SYNC_EVERY_HOURS: nil) { assert_equal "2", AutoSyncScheduler.cron_hours(2) }
  end

  test "repeats through the day from the configured hour" do
    ClimateControl.modify(AUTO_SYNC_EVERY_HOURS: "4") { assert_equal "2,6,10,14,18,22", AutoSyncScheduler.cron_hours(2) }
    ClimateControl.modify(AUTO_SYNC_EVERY_HOURS: "12") { assert_equal "9,21", AutoSyncScheduler.cron_hours(21) }
  end

  test "ignores intervals that would leave uneven gaps" do
    %w[0 -4 5 24 abc].each do |value|
      ClimateControl.modify(AUTO_SYNC_EVERY_HOURS: value) { assert_equal "2", AutoSyncScheduler.cron_hours(2) }
    end
  end
end
