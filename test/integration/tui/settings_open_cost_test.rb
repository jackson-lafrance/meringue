# frozen_string_literal: true

require "test_helper"
require "support/tui_support"
require "tmpdir"

# Guards two user-reported symptoms around `/config`:
#
# 1. Appearance must list Density with exactly the three presets. A build that
#    predates the density setting shows Theme and Animations only, so the
#    rendered Appearance page (not just the schema) is what is asserted.
# 2. Opening `/config` must not do blocking work before the first frame. The
#    harness probe runs a subprocess and is only ever reached from the row the
#    user activates; opening Settings must never call it, and must ask for the
#    filesystem-only availability snapshot once rather than per frame.
class TuiSettingsOpenCostTest < Minitest::Test
  include TUISupport

  TAB = "\t"

  def setup
    @original_theme = Meringue::TUI::Style.current_colorscheme
    @tmpdir = Dir.mktmpdir("meringue-settings-open-cost")
    @config_path = File.join(@tmpdir, "config.toml")
    File.write(@config_path, <<~TOML)
      [settings]
      schema_version = 1
      [tui]
      colorscheme = "meringue"
    TOML
    @config = Meringue::Config.load(path: @config_path)
    @layout = Meringue::TUI::Layout.new
    @availability_calls = 0
    @probe_calls = 0
    @app = Meringue::TUI::App.new(
      layout: @layout,
      config: @config,
      harness_availability_provider: lambda do
        @availability_calls += 1
        { "pi" => { "status" => Meringue::Harness::Availability::INSTALLED, "executable" => "pi" } }
      end,
      harness_probe: lambda do |_provider|
        @probe_calls += 1
        { "status" => Meringue::Harness::Availability::RUNNABLE }
      end
    )
    @state = TUISupport.empty_state
    @app.instance_variable_set(:@last_render_width, 100)
    @app.instance_variable_set(:@last_render_height, 30)
  end

  def teardown
    Meringue::TUI::Style.configure!(@original_theme)
    FileUtils.remove_entry(@tmpdir) if File.exist?(@tmpdir)
  end

  def test_config_appearance_page_lists_density_with_the_three_presets
    assert @app.send(:handle_local_navigation_command, "/config", @state)
    assert_equal 1, @app.send(:settings_categories).index("Appearance"), "Appearance is the second category"
    @app.send(:handle_key_safely, TAB, +"", 0, -1, nil, compose)
    assert_equal "Appearance", @app.send(:settings_category)

    frame = @app.render(compose, width: 100, height: 30, color: false)
    assert_includes frame, "Density"
    assert_equal %w[Theme Density Animations], @app.send(:settings_rows).map { |row| row.fetch("label") }

    density = @app.send(:settings_rows).find { |row| row.fetch("id") == "appearance.density" }
    assert_equal %w[compact cozy comfortable], density.fetch("options")
    assert_equal "cozy", density.fetch("value"), "cozy is the default when tui.density is unset"
  end

  def test_opening_config_does_not_probe_a_harness_and_reads_availability_once
    assert @app.send(:handle_local_navigation_command, "/config", @state)
    3.times { @app.render(compose, width: 100, height: 30, color: false) }

    assert_equal 0, @probe_calls, "the harness probe spawns a process and must stay behind the explicit check row"
    assert_equal 1, @availability_calls, "availability is snapshotted once per open, not once per frame"
  end

  def test_reopening_config_rebuilds_the_draft_from_the_current_file_without_probing
    assert @app.send(:handle_local_navigation_command, "/config", @state)
    assert @app.send(:close_settings)
    File.write(@config_path, "#{File.read(@config_path)}density = \"comfortable\"\n")
    @config = Meringue::Config.load(path: @config_path)
    @app.instance_variable_set(:@config, @config)

    assert @app.send(:handle_local_navigation_command, "/config", @state)
    @app.send(:handle_key_safely, TAB, +"", 0, -1, nil, compose)
    density = @app.send(:settings_rows).find { |row| row.fetch("id") == "appearance.density" }

    assert_equal "comfortable", density.fetch("value")
    assert_equal 0, @probe_calls
    assert_equal 2, @availability_calls
  end

  private

  def compose
    @app.send(:compose_state, -> { @state }, "", -1, 0)
  end
end
