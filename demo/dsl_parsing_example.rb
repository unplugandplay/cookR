#!/usr/bin/env ruby
require_relative '../lib/cookR'

command = ['Implement auth module with JWT', 'review', 'x3', 'ralph', '5', 'DONE if all tests pass', 'v2', 'pick', 'cleanest implementation']

puts '===================================================================='
puts 'DSL PARSING EXAMPLE'
puts '===================================================================='
puts
puts 'Command Line Input:'
puts '  cookR "Implement auth module with JWT" review x3 ralph 5'
puts '        "DONE if all tests pass" v2 pick "cleanest implementation"'
puts
puts 'Tokens: ' + command.inspect
puts

parser = CookR::Parser.new(command)
ast = parser.parse

def print_ast(node, indent = 0)
  prefix = '  ' * indent
  case node
  when Hash
    puts prefix + '{'
    node.each do |key, value|
      if value.is_a?(Hash)
        puts prefix + '  ' + key.inspect + ' => '
        print_ast(value, indent + 2)
      elsif value.is_a?(Array)
        puts prefix + '  ' + key.inspect + ' => ['
        value.each { |item| print_ast(item, indent + 2) }
        puts prefix + '  ]'
      else
        puts prefix + '  ' + key.inspect + ' => ' + value.inspect + ','
      end
    end
    puts prefix + '}'
  when Array
    node.each { |item| print_ast(item, indent) }
  else
    puts prefix + node.inspect
  end
end

puts 'AST Output:'
print_ast(ast)

puts
puts '===================================================================='
puts 'Execution Flow (What the Executor Does):'
puts '===================================================================='
puts
puts 'COMPOSITION (v2)'
puts '  BRANCH 1'
puts '    RALPH (max 5 tasks)'
puts '      REPEAT (x3)'
puts '        REVIEW loop'
puts '          WORK: "Implement auth..."'
puts '          --> Review -> Gate'
puts '          (repeat 3x per iteration)'
puts '        x 3 passes'
puts '      --> Ralph Gate: "DONE if all tests..."'
puts '      (up to 5 tasks)'
puts '  BRANCH 2 (identical structure)'
puts '  --> PICK resolver: "cleanest implementation"'
puts '      (merges winner into current branch)'
puts
puts 'Parsed Flags:'
puts '  show_request: ' + parser.parsed_flags[:show_request].inspect
