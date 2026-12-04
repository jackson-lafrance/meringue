# frozen_string_literal: true

module Meringue
  module TUI
    module DisplayDensity
      STATE_KEY = "_ui_density"
      # Preserve tree groups in Compact; add space around issue subtrees before
      # spreading out individual agents, which are often read together.
      SPACING = {
        "compact" => { chat: 0, tree_group: 1, tree_issue: 0, tree_agent: 0 }.freeze,
        "cozy" => { chat: 1, tree_group: 2, tree_issue: 1, tree_agent: 0 }.freeze,
        "comfortable" => { chat: 2, tree_group: 2, tree_issue: 2, tree_agent: 1 }.freeze
      }.freeze

      def self.spacing(state)
        SPACING.fetch(state[STATE_KEY]) { SPACING.fetch(Config::DEFAULT_UI_DENSITY) }
      end
    end
  end
end
