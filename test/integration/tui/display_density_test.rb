# frozen_string_literal: true

require "test_helper"
require "support/tui_support"

class TuiDisplayDensityTest < Minitest::Test
  include TUISupport

  DENSITY_KEY = Meringue::TUI::DisplayDensity::STATE_KEY
  WIDTH = 100
  HEIGHT = 18
  WORKER = "P1-I1-W2"

  def test_log_spacing_is_between_messages_and_keeps_scrolled_text_targets_aligned
    layout = Meringue::TUI::Layout.new
    state = composed_state(empty_state.merge("logs" => [
      log_record("L1", "source_type" => "worker", "source_id" => WORKER,
        "message" => "Last report #{"detail " * 24}ends-here", "timestamp" => "2026-07-11T00:00:01Z")
    ]), chat: {
      "messages" => [
        { "id" => 1, "role" => "user", "text" => (1..20).map { |i| "line #{i}" }.join("\n"), "timestamp" => "2026-07-11T00:00:00Z" },
        { "id" => 2, "role" => "user", "text" => "hidden", "visible" => false }
      ]
    }, scroll: { "offsets" => { "logs" => 1 } })

    # Reuse the layout to check that changing the preset invalidates its cached row positions.
    %w[compact cozy comfortable].each_with_index do |preset, gap|
      state[DENSITY_KEY] = preset
      lines = layout.logs_text_lines(state, width: WIDTH, height: HEIGHT)
      user_end = lines.index { |line| line.end_with?("line 20") }
      header = lines.index { |line| line.include?(WORKER) }
      report = lines.index { |line| line.include?("Last report") }
      assert_equal Array.new(gap, ""), lines[(user_end + 1)...header], preset
      assert_match(/ends-here\z/, lines.last, preset)
      assert_equal gap, lines.count(&:empty?), "no leading/trailing spacing or spacing within the report"

      window = layout.logs_visible_window(state, width: WIDTH, height: HEIGHT)
      assert_equal lines.length - 1, window.fetch("finish_index"), "one row scrolled back"
      # The scrollback label occupies the first row before message content.
      y = 2 + report - window.fetch("start_index")
      frame = render_lines(state, width: WIDTH, height: HEIGHT, layout: layout)
      assert_includes frame.fetch(y), "Last report", preset
      # At width 100 the logs content starts at cell 38, plus the two-cell agent gutter.
      assert_equal WORKER, layout.logs_worker_at(state, width: WIDTH, height: HEIGHT, x: 40, y: y)
      range = layout.logs_text_paragraph_range(state, width: WIDTH, height: HEIGHT, line_index: report)
      assert_equal({ "start_line" => report, "end_line" => lines.length - 1 }, range)

      next if gap.zero?

      spacer = header - 1
      spacer_y = 2 + spacer - window.fetch("start_index")
      assert_nil layout.logs_worker_at(state, width: WIDTH, height: HEIGHT, x: 40, y: spacer_y)
      assert_nil layout.logs_text_paragraph_range(state, width: WIDTH, height: HEIGHT, line_index: spacer)
      assert_equal({ "line" => spacer, "column" => 0 }, layout.logs_text_position(state,
        width: WIDTH, height: HEIGHT, x: 40, y: spacer_y))
    end
  end

  def test_tree_spacers_and_guides_have_no_item_id_and_do_not_break_scrolled_hit_testing
    pane = Meringue::TUI::Panes::AgentTreePane.new
    layout = Meringue::TUI::Layout.new(agent_tree_pane: pane)
    state = tree_state(
      projects: [project_record("P1", "name" => "A project name that wraps across several rows"),
        project_record("P2", "name" => "Last project")],
      issues: [issue_record("P1-I1"), issue_record("P1-I2", "parent_issue_id" => "P1-I1"),
        issue_record("P1-I3", "parent_issue_id" => "P1-I1"), issue_record("P1-I4")],
      agents: [agent_record("H1"), agent_record("H2"), agent_record("P1-I1-W1", "issue_id" => "P1-I1"),
        agent_record(WORKER, "issue_id" => "P1-I1", "harness_metadata" => { "title" => "Wrap this worker title across several terminal rows" })]
    )

    { "compact" => [1, 0, 0], "cozy" => [2, 1, 0], "comfortable" => [2, 2, 1] }.each do |preset, (groups, issues, agents)|
      state[DENSITY_KEY] = preset
      rows = pane.lines(state, width: 30)
      ids = pane.line_item_ids(state, width: 30)
      assert_equal rows.length, ids.length, preset
      assert_equal "P2", ids.last, "no trailing spacer"
      assert_equal Array.new(groups, nil), between_items(ids, "H2", "P1"), preset
      assert_equal Array.new(groups, nil), between_items(ids, "P1-I4", "P2"), preset
      assert_equal Array.new(issues, nil), between_items(ids, "P1-I2", "P1-I3"), preset
      assert_equal Array.new(issues, nil), between_items(ids, "P1-I3", "P1-I4"), preset
      assert_equal Array.new(agents, nil), between_items(ids, "H1", "H2"), preset
      assert_equal Array.new(agents, nil), between_items(ids, "P1-I1-W1", WORKER), preset
      assert_equal [], between_items(ids, "P1-I1", "P1-I1-W1"), "keep parents with their children"
      assert_match(/\A[ │]+\z/, plain_line(rows.fetch(ids.index("P1-I3") - 1))) if issues.positive?

      range = layout.agent_tree_item_line_range(state, width: WIDTH, height: HEIGHT, item_id: WORKER)
      assert_operator range.last, :>, range.first, "fixture worker must wrap"
      offset = layout.agent_tree_scroll_offset_for_line(state, width: WIDTH, height: HEIGHT,
        line_index: range.first, last_line_index: range.last)
      scrolled = state.merge("_scroll" => { "offsets" => { "agent_tree" => offset } })
      assert_operator offset, :>, 0, "revealing the wrapped worker requires scrolling"
      range.first.upto(range.last) do |index|
        assert_equal WORKER, layout.agent_tree_item_at(scrolled, width: WIDTH, height: HEIGHT, x: 3, y: 1 + index - offset)
      end

      scrolled = state.merge("_scroll" => { "offsets" => { "agent_tree" => rows.length } })
      window = layout.agent_tree_visible_window(scrolled, width: WIDTH, height: HEIGHT)
      assert_equal rows.length, window.fetch("finish_index"), "offset clamps at the last item"
      start = window.fetch("start_index")
      # Even a spacer with a visible branch guide does not select an item.
      if issues.positive?
        spacer = ids.index("P1-I4") - 1
        assert_nil layout.agent_tree_item_at(scrolled, width: WIDTH, height: HEIGHT, x: 5, y: 1 + spacer - start)
      end
      frame = render_lines(scrolled, width: WIDTH, height: HEIGHT, layout: layout)
      assert_includes frame.fetch(rows.length - start), "Last project", preset
    end
  end

  private

  def between_items(ids, before, after)
    ids[(ids.rindex(before) + 1)...ids.index(after)]
  end
end
