# Agent configuration has one writer

Claude Code, Codex and OpenCode come from the daily cached `llm-agents` input and use Home Manager's native modules; app-owned mutable state remains mutable rather than being replaced wholesale. Factory hooks, plugins and MCP declarations move to a pinned Factory `homeModules.factory`, ending direct bootstrap writes to agent configuration. Agent updates build and smoke-test before activation and never commit or push Git history automatically.
