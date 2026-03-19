#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative '../lib/cookR'
require_relative '../lib/cookR/dsl/builder'

puts '=' * 70
puts 'CookR Brainstorm DSL Demo'
puts '=' * 70

# Example 1: Divergent Brainstorm
puts "\n--- Example 1: Divergent Brainstorm ---"
puts "Generate many different ideas exploring various angles"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("How to improve remote work") do
  brainstorm count: 5, style: :divergent
end

puts "Code:"
puts '  cook("How to improve remote work") do'
puts '    brainstorm count: 5, style: :divergent'
puts '  end'
puts
puts "AST:"
require 'pp'
PP.pp(ast)

# Example 2: SCAMPER Technique
puts "\n" + "=" * 70
puts "--- Example 2: SCAMPER Brainstorm ---"
puts "Substitute, Combine, Adapt, Modify, Put to use, Eliminate, Reverse"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("Improve a coffee mug") do
  brainstorm count: 7, style: :scamper
end

puts "Code:"
puts '  cook("Improve a coffee mug") do'
puts '    brainstorm count: 7, style: :scamper'
puts '  end'
puts
puts "AST:"
PP.pp(ast)

# Example 3: Six Thinking Hats
puts "\n" + "=" * 70
puts "--- Example 3: Six Thinking Hats ---"
puts "White, Red, Black, Yellow, Green, Blue perspectives"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("Should we build this feature?") do
  brainstorm count: 6, style: :'6hats'
end

puts "Code:"
puts '  cook("Should we build this feature?") do'
puts '    brainstorm count: 6, style: :\'6hats\''
puts '  end'
puts
puts "AST:"
PP.pp(ast)

# Example 4: Random Word Association
puts "\n" + "=" * 70
puts "--- Example 4: Random Word Association ---"
puts "Force connections between random words and the problem"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("New marketing campaign ideas") do
  brainstorm count: 5, style: :random
end

puts "Code:"
puts '  cook("New marketing campaign ideas") do'
puts '    brainstorm count: 5, style: :random'
puts '  end'
puts
puts "AST:"
PP.pp(ast)

# Example 5: Convergent Brainstorm
puts "\n" + "=" * 70
puts "--- Example 5: Convergent Brainstorm ---"
puts "Start broad, then narrow down to best ideas"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("Architecture for new system") do
  brainstorm count: 3, style: :convergent
end

puts "Code:"
puts '  cook("Architecture for new system") do'
puts '    brainstorm count: 3, style: :convergent'
puts '  end'
puts
puts "AST:"
PP.pp(ast)

# Example 6: Morphological Analysis
puts "\n" + "=" * 70
puts "--- Example 6: Morphological Analysis ---"
puts "Break into dimensions, list alternatives, combine systematically"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("Design a new transportation method") do
  brainstorm count: 4, style: :morphological
end

puts "Code:"
puts '  cook("Design a new transportation method") do'
puts '    brainstorm count: 4, style: :morphological'
puts '  end'
puts
puts "AST:"
PP.pp(ast)

# Example 7: Brainstorm without review
puts "\n" + "=" * 70
puts "--- Example 7: Quick Brainstorm (no review) ---"
puts "Fast ideation without quality gates"
puts

builder = CookR::DSL::Builder.new
ast = builder.cook("Blog post topics") do
  brainstorm count: 10, style: :divergent, review: false
end

puts "Code:"
puts '  cook("Blog post topics") do'
puts '    brainstorm count: 10, style: :divergent, review: false'
puts '  end'
puts
puts "AST:"
PP.pp(ast)

puts "\n" + "=" * 70
puts "Brainstorm Styles Reference"
puts "=" * 70
puts
puts "  :divergent      - Generate many wildly different ideas"
puts "  :convergent     - Start broad, narrow to best ideas"
puts "  :scamper        - SCAMPER technique (7 categories)"
puts "  :morphological  - Break into dimensions, combine alternatives"
puts "  :'6hats'        - Six Thinking Hats perspectives"
puts "  :random         - Random word association"
puts
puts "Options:"
puts "  count:   Number of ideas to generate (default: 5)"
puts "  style:   Brainstorming technique (default: :divergent)"
puts "  review:  Whether to review ideas (default: true)"
puts
puts "=" * 70
puts "Demo Complete!"
puts "=" * 70
