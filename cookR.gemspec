# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = 'cookR'
  spec.version = '0.1.0'
  spec.summary = 'Ruby port of cook - sandboxed agent loop CLI'
  spec.description = 'A Ruby implementation of the cook CLI for orchestrating LLM agent workflows'
  spec.authors = ['Generated']
  spec.license = 'MIT'
  spec.homepage = ''

  spec.files = Dir['lib/**/*.rb'] + ['bin/cookR']
  spec.executables = ['cookR']
  spec.require_paths = ['lib']

  spec.required_ruby_version = '>= 3.0.0'
end
