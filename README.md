# cookR

A Ruby port of the **cook** CLI — a sandboxed agent loop for orchestrating LLM agent workflows.

## Overview

CookR implements the same core architecture as the TypeScript `cook` CLI:

1. **CLI Entry Point** (`bin/cookR`) - Parses commands and dispatches to handlers
2. **Parser** (`lib/cookR/parser.rb`) - Transforms CLI arguments into an AST
3. **Executor** (`lib/cookR/executor.rb`) - Recursively executes the AST
4. **Native Runner** (`lib/cookR/native_runner.rb`) - Spawns agent CLIs as subprocesses
5. **Template Engine** (`lib/cookR/template.rb`) - Renders COOK.md templates

## Installation

```bash
cd cookR
bundle install
# Or install locally:
gem build cookR.gemspec
gem install cookR-0.1.0.gem
```

## Usage

```bash
# Initialize a project
cookR init

# Simple work call
cookR "Implement dark mode"

# Work with review loop
cookR "Implement dark mode" review

# Work with custom review prompts
cookR "Implement dark mode" "Review for accessibility" "DONE if no High issues"

# Repeat work N times
cookR "Refactor code" x3

# Parallel versions with pick resolver
cookR "Implement feature" v3 pick "cleanest implementation"

# VS mode with merge
cookR "Approach A" vs "Approach B" merge "best of both"

# Ralph outer loop
cookR "Read plan.md, do next task" ralph 5 "DONE if plan complete, else NEXT"

# Check setup
cookR doctor
```

## Testing

### Run All Tests

```bash
cd cookR
rspec
```

### Run Specific Test File

```bash
rspec spec/parser_spec.rb
rspec spec/integration_spec.rb
```

### Live Test (Simulated Agents)

Run a full demonstration with mock agents (no LLM API required):

```bash
ruby -Ilib bin/cookR-test
```

This simulates a complete cook run with a review loop, showing:
- Work iteration generating code
- Review step analyzing the code
- Gate step deciding DONE/ITERATE
- Multiple iterations until convergence

## Architecture

The 5 essential scripts doing the magic:

### 1. Parser (`lib/cookR/parser.rb`)

Parses the custom DSL grammar from ARGV. Implements:
- Reserved keywords: `review`, `ralph`, `race`, `repeat`, `vs`, `pick`, `merge`, `compare`
- Shorthand patterns: `xN` (repeat), `vN` (race)
- Duck-typed positional args
- Left-to-right operator wrapping

Produces a recursive AST with node types:
- `:work` - Single LLM call
- `:repeat` - Sequential repetition
- `:review` - Review→gate loop
- `:ralph` - Outer task loop
- `:composition` - Parallel branches

**Test coverage:** 39 examples covering all DSL patterns

### 2. Executor (`lib/cookR/executor.rb`)

The execution engine that walks the AST:
- `execute_work` - Single agent call
- `execute_repeat` - Sequential repetition
- `execute_review` - Work→review→gate loop with iteration
- `execute_ralph` - Outer gate for task progression
- `execute_composition` - Parallel worktrees + resolver

**Test coverage:** Integration tests with mock agents

### 3. Native Runner (`lib/cookR/native_runner.rb`)

Spawns agent CLIs as subprocesses:
- Supports `claude`, `codex`, and `kimi` agents
- Handles env var passthrough from config
- Streams output line by line

### 4. Template Engine (`lib/cookR/template.rb`)

Renders COOK.md as an ERB template with variables:
- `step` - Current step name
- `prompt` - Step prompt
- `last_message` - Previous output
- `iteration` - Current iteration
- `max_iterations` - Max iterations
- `log_file` - Session log path
- `ralph_iteration` - Ralph task number
- `repeat_pass` - Repeat pass number

**Test coverage:** 7 examples

### 5. Race/Composition Manager (`lib/cookR/race.rb`)

Handles parallel execution:
- Git worktree creation/management
- Parallel process spawning
- Judge prompt building for resolvers
- Result parsing (PICK N)

**Test coverage:** 13 examples

## Test Suite Overview

```
125 examples, 0 failures

CookR::Parser          # 39 examples - DSL parsing
CookR::Template        # 7 examples  - Template rendering
CookR::Config          # 15 examples - Configuration loading
CookR::AgentLoop       # 12 examples - Loop logic
CookR::Race            # 13 examples - Worktree management
CookR::Logger          # 8 examples  - Logging
CookR::Executor        # 5 examples  - Execution
CookR::NativeRunner    # 3 examples  - Agent spawning
Kimi Code Support      # 9 examples  - Kimi agent integration
Brainstorm DSL         # 8 examples  - Brainstorming methods
Integration Tests      # 14 examples - End-to-end with mocks
```

## Differences from TypeScript cook

- **No TUI**: Ruby version uses simple console output instead of React/ink
- **No Docker sandbox**: Currently only supports `agent` sandbox mode
- **Simpler animation**: No animated status bars (just text output)
- **ERB templates**: Uses ERB instead of JavaScript template literals
- **More tests**: 125 comprehensive test examples

## Ruby DSL (Programmatic API)

CookR provides a Ruby DSL for programmatically building cook workflows:

```ruby
require 'cookR'
require 'cookR/dsl/builder'
```

### 1. Simple Work

```ruby
cook("Implement dark mode")
# => {type: :work, prompt: "Implement dark mode"}
```

### 2. Work with Review

```ruby
cook("Implement auth") do
  review "Check for bugs", "DONE if clean", "Fix issues", max_iterations: 5
end
# => {type: :review, inner: {type: :work, ...}, ...}
```

### 3. Work with Repeat

```ruby
cook("Refactor code") do
  repeat 3
  review
end
# => {type: :review, inner: {type: :repeat, inner: {...}, count: 3}, ...}
```

### 4. Ralph Loop

```ruby
cook do
  work "Read plan.md, do next task"
  review
  ralph 5, "DONE if plan complete"
end
# => {type: :ralph, inner: {type: :review, ...}, max_tasks: 5, ...}
```

### 5. Full Complex Composition

```ruby
composition resolver: :pick, criteria: "cleanest implementation" do
  branch do
    work "Implement auth module with JWT"
    review max_iterations: 3
    repeat 3
    ralph 5, "DONE if all tests pass"
  end
  branch do
    work "Implement auth module with JWT"
    review max_iterations: 3
    repeat 3
    ralph 5, "DONE if all tests pass"
  end
end
```

**Generated AST Structure:**

```
COMPOSITION (v2)
├── BRANCH 1
│   └── RALPH (max_tasks: 5, gate_prompt: "...")
│       └── REPEAT (count: 3)
│           └── REVIEW (max_iterations: 3)
│               └── WORK ("Implement auth module with JWT")
└── BRANCH 2 (same structure)
    └── ...
```

### 6. VS Sugar Syntax

```ruby
approach1 = cook("Implement with JWT") { review; repeat 2 }
approach2 = cook("Implement with Sessions") { review; repeat 2 }
approach1.vs(approach2).pick("best security")
```

### 7. Brainstorming ⭐ NEW

Dedicated brainstorming method with multiple techniques:

```ruby
# Divergent thinking - many different ideas
cook("How to improve remote work") do
  brainstorm count: 5, style: :divergent
end

# SCAMPER technique
cook("Improve a coffee mug") do
  brainstorm count: 7, style: :scamper
end

# Six Thinking Hats
cook("Should we build this feature?") do
  brainstorm count: 6, style: :'6hats'
end

# Quick brainstorm without review
cook("Blog post topics") do
  brainstorm count: 10, style: :divergent, review: false
end
```

**Brainstorm Styles:**

| Style | Description |
|-------|-------------|
| `:divergent` | Generate many wildly different ideas |
| `:convergent` | Start broad, narrow to best ideas |
| `:scamper` | SCAMPER technique (Substitute, Combine, Adapt, Modify, Put to use, Eliminate, Reverse) |
| `:morphological` | Break into dimensions, combine alternatives systematically |
| `:'6hats'` | Six Thinking Hats (White, Red, Black, Yellow, Green, Blue) |
| `:random` | Random word association for unexpected connections |

**Brainstorm Options:**
- `count:` Number of ideas to generate (default: 5)
- `style:` Brainstorming technique (default: `:divergent`)
- `review:` Whether to review ideas (default: true)

### Executing the DSL

```ruby
# Build the AST
builder = CookR::DSL::Builder.new
ast = builder.cook("Implement feature") do
  review
  ralph 10, "DONE if complete"
end

# Execute it
executor = CookR::Executor.new([])
result = executor.execute(ast, ctx)
```

The DSL methods return `self` for chaining, and `to_ast` converts the chain to the same AST structure used by the CLI parser.

## Supported Agents

### Claude Code (claude)
```bash
cookR --agent claude "Implement feature"
```
Default model: `opus`

### Codex (codex)
```bash
cookR --agent codex "Implement feature"
```
Default model: `gpt-5-codex`

### Kimi Code (kimi) ⭐ NEW
```bash
cookR --agent kimi "Implement feature"
# or set in .cook/config.json
```
Default model: `kimi-k2-0711-preview`

Requirements:
- `kimi` CLI installed (`pip install kimi-cli`)
- Authenticated via `kimi login` or `KIMI_API_KEY` env var

## Configuration

`.cook/config.json`:

```json
{
  "agent": "claude",
  "sandbox": "agent",
  "steps": {
    "work": { "agent": "codex", "model": "gpt-5-codex" },
    "review": { "agent": "claude", "model": "opus" },
    "gate": {},
    "iterate": {},
    "ralph": {}
  },
  "env": ["CLAUDE_CODE_OAUTH_TOKEN"]
}
```

## Demo Scripts

Check the `demo/` directory for working examples:

```bash
# DSL parsing demonstration
ruby demo/dsl_parsing_example.rb

# Full Ruby DSL demonstration
ruby demo/ruby_dsl_demo.rb

# Brainstorm DSL demonstration
ruby demo/brainstorm_demo.rb
```

## License

MIT
