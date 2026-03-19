# frozen_string_literal: true

module CookR
  class Template
    DEFAULT_COOK_MD = <<~TEMPLATE
      # COOK.md

      ## Project Instructions

      ## Agent Loop

      Step: **<%= step %>** | Iteration: <%= iteration %>/<%= max_iterations %>

      ### Task
      <%= prompt %>

      <% if last_message && !last_message.empty? %>
      ### Previous Output
      <%= last_message %>
      <% end %>

      ### History
      Session log: <%= log_file %>
      Read the session log for full context from previous steps.
    TEMPLATE

    def self.render_template(cook_md, ctx)
      # Use ERB for template rendering
      require 'erb'

      template = ERB.new(cook_md, trim_mode: '-')

      # Bind context variables
      b = binding
      ctx.each do |key, value|
        b.local_variable_set(key, value)
      end

      template.result(b)
    rescue => err
      raise CookRError, "Template error in COOK.md: #{err.message}"
    end

    def self.load_cook_md(project_root)
      path = File.join(project_root, 'COOK.md')
      File.exist?(path) ? File.read(path) : DEFAULT_COOK_MD
    end
  end
end
