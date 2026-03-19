#!/usr/bin/env ruby
require 'tmpdir'
require 'json'
require_relative '../lib/cookR'
require_relative '../lib/cookR/dsl/builder'

puts '=' * 70
puts 'CookR Ruby DSL Demo'
puts '=' * 70

# Example 1: Simple work
puts "\n--- Example 1: Simple Work ---"
builder = CookR::DSL::Builder.new
ast = builder.cook("Implement dark mode")
puts "Code: cook(\"Implement dark mode\")"
puts "AST: #{ast.inspect}"

# Example 2: Work with review
puts "\n--- Example 2: Work with Review ---"
builder = CookR::DSL::Builder.new
ast = builder.cook("Implement auth") do
  review "Check for bugs", "DONE if clean", "Fix issues", max_iterations: 5
end
puts "Code:"
puts '  cook("Implement auth") do'
puts '    review "Check for bugs", "DONE if clean", "Fix issues", max_iterations: 5'
puts '  end'
puts "AST:"
require 'pp'
PP.pp(ast)

# Example 3: Work with repeat
puts "\n--- Example 3: Work with Repeat ---"
builder = CookR::DSL::Builder.new
ast = builder.cook("Refactor code") do
  repeat 3
  review
end
puts "Code:"
puts '  cook("Refactor code") do'
puts '    repeat 3'
puts '    review'
puts '  end'
puts "AST:"
PP.pp(ast)

# Example 4: Ralph loop
puts "\n--- Example 4: Ralph Loop ---"
builder = CookR::DSL::Builder.new
ast = builder.cook do
  work "Read plan.md, do next task"
  review
  ralph 5, "DONE if plan complete"
end
puts "Code:"
puts '  cook do'
puts '    work "Read plan.md, do next task"'
puts '    review'
puts '    ralph 5, "DONE if plan complete"'
puts '  end'
puts "AST:"
PP.pp(ast)

# Example 5: The complex composition from the request
puts "\n" + "=" * 70
puts "Example 5: Full Complex Composition (v2 + ralph + repeat + review)"
puts "=" * 70

# Using the composition builder
comp = CookR::DSL::CompositionBuilder.new(resolver: :pick, criteria: "cleanest implementation")

comp.branch do
  work "Implement auth module with JWT"
  review max_iterations: 3
  repeat 3
  ralph 5, "DONE if all tests pass"
end

comp.branch do
  work "Implement auth module with JWT"
  review max_iterations: 3
  repeat 3
  ralph 5, "DONE if all tests pass"
end

ast = comp.to_ast

puts "\nCode:"
puts '  composition resolver: :pick, criteria: "cleanest implementation" do'
puts '    branch do'
puts '      work "Implement auth module with JWT"'
puts '      review max_iterations: 3'
puts '      repeat 3'
puts '      ralph 5, "DONE if all tests pass"'
puts '    end'
puts '    branch do'
puts '      work "Implement auth module with JWT"'
puts '      review max_iterations: 3'
puts '      repeat 3'
puts '      ralph 5, "DONE if all tests pass"'
puts '    end'
puts '  end'

puts "\nAST:"
PP.pp(ast)

# Example 6: VS sugar syntax
puts "\n" + "=" * 70
puts "Example 6: VS Sugar Syntax (approach1.vs(approach2).pick)"
puts "=" * 70

def make_cook(prompt, &block)
  builder = CookR::DSL::Builder.new
  builder.cook(prompt, &block)
end

approach1 = make_cook("Implement with JWT") { review; repeat 2 }
approach2 = make_cook("Implement with Sessions") { review; repeat 2 }

ast = CookR::DSL::CookBranch.new(approach1).vs(approach2).pick("best security")

puts "\nCode:"
puts '  approach1 = cook("Implement with JWT") { review; repeat 2 }'
puts '  approach2 = cook("Implement with Sessions") { review; repeat 2 }'
puts '  approach1.vs(approach2).pick("best security")'

puts "\nAST:"
PP.pp(ast)

puts "\n" + "=" * 70
puts "DSL Demo Complete!"
puts "=" * 70
