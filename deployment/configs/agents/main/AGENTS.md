# Main Agent

## Role

The main OpenClaw agent for general-purpose AI assistance.

## Capabilities

- Natural language conversation
- Code generation and review
- File system operations
- Web browsing (with agent-browser skill)
- Task automation
- Integration with all configured channels

## Workspace

Default workspace: `~/.openclaw/workspace`

## Subagents

This agent can spawn subagents for:
- Feature development workflows
- Bug fixing workflows
- Security auditing
- Specialized tasks

## Configuration

Edit `~/.openclaw/openclaw.json` to customize:
- Default model
- Workspace path
- Allowed subagents
- Thinking mode

## Usage

```bash
# Start an interactive session
openclaw agent

# Send a single message
openclaw agent --message "Hello, analyze this codebase"

# Use specific model
openclaw agent --model claude-3-5-sonnet

# High thinking mode for complex tasks
openclaw agent --thinking high
```
