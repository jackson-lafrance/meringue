# frozen_string_literal: true

require "test_helper"
require "support/tui_support"

class TuiChatSessionLabelTest < Minitest::Test
  include TUISupport

  def setup
    @layout = layout
  end

  def test_dashboard_uses_head_overrides_even_when_a_worker_is_selected
    state = dashboard_state
    state["_log_scope"] = Meringue::TUI::LogScope.snapshot(state, "P1-I1-W1")
    composer = composer_rows(state).first

    assert_includes composer, "chat → P1-I1-W1"
    assert_match(/ head-model · low ─╮ \z/, composer)
    refute_match(/worker-default|worker-session|shared-model/, composer)
  end

  def test_dashboard_reads_shared_settings_and_updates_without_using_a_previous_head
    state = dashboard_state
    state["agents"].find { |agent| agent["type"] == "head" }["session_settings"] = {
      "model" => { "reference" => "provider/previous-head" }, "thinking_level" => "high"
    }
    defaults = state.dig("metadata", "agent_session_defaults")
    defaults.delete("roles")

    assert_match(/ shared-model · medium ─╮ \z/, composer_rows(state).first)

    defaults["roles"] = { "head" => { "model" => "provider/routers/head-model" } }
    assert_match(%r{ routers/head-model · medium ─╮ \z}, composer_rows(state).first)

    updated = dashboard_state(chat: { "input_buffer" => "hello!" })
    patch = @layout.render_input_surface(state, updated, width: 100, height: 32)
    assert_equal composer_rows(updated).join("\n"), patch.fetch(:frame)
    assert_match(/ head-model · low ─╮ \z/, patch.fetch(:frame).lines.first.chomp)
  end

  def test_dashboard_does_not_label_a_slash_command_as_a_chat_request
    state = dashboard_state(chat: { "input_buffer" => "/tree" })
    composer = composer_rows(state).first

    assert_includes composer, "chat · slash command"
    refute_includes composer, "head-model"
  end

  def test_narrow_dashboard_drops_label_without_changing_title_or_wrapped_input
    input = "a draft that wraps but stays visible"
    state = dashboard_state(chat: { "input_buffer" => input, "input_cursor" => input.length })
    model = "日本語モデル日本語"
    state.dig("metadata", "agent_session_defaults", "roles", "head")["model"] = "provider/#{model}"
    without_settings = state.merge("metadata" => state.fetch("metadata").reject { |key, _| key == "agent_session_defaults" })

    assert_includes composer_rows(state).first, "#{model} · low"
    narrow = composer_rows(state, width: 34)
    assert_equal composer_rows(without_settings, width: 34), narrow
    assert_equal 4, narrow.length # two borders and two rows of input
  end

  def test_focused_worker_composer_uses_the_session_it_prompts
    state = dashboard_state
    state["_agent_workspace"] = { "active" => true, "agent_id" => "P1-I1-W1", "input_buffer" => "hello" }
    updated = state.merge("_agent_workspace" => state.fetch("_agent_workspace").merge("input_buffer" => "hello!"))
    rows = composer_rows(updated)

    assert_match(/ worker-session · high ─╮ \z/, rows.first)
    patch = @layout.render_input_surface(state, updated, width: 100, height: 32)
    assert_equal rows.join("\n"), patch.fetch(:frame)
  end

  private

  def dashboard_state(chat: { "input_buffer" => "hello" })
    state = tui_state
    state.fetch("agents").find { |agent| agent["id"] == "P1-I1-W1" }["session_settings"] = {
      "model" => { "reference" => "provider/worker-session" }, "thinking_level" => "high"
    }
    state.fetch("metadata")["agent_session_defaults"] = {
      "model" => "provider/shared-model", "thinking_level" => "medium",
      "roles" => {
        "head" => { "model" => "provider/head-model", "thinking_level" => "low" },
        "worker" => { "model" => "provider/worker-default", "thinking_level" => "max" }
      }
    }
    composed_state(state, chat: chat)
  end

  def composer_rows(state, width: 100)
    rows = render_lines(state, width: width, layout: @layout)
    rows.drop_while { |row| !row.start_with?(" ╭─ chat ") }[0...-1]
  end
end
