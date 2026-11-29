# 0008 MCP: one tool layer over the core, local over stdio first, remote with OAuth later

- Status: accepted
- Date: 2026-11-29
- Deciders: Claude (the owner asked for a solid, industry-grade choice)

## Context

The owner wants AI assistants (Claude Code, Codex, Ollama) to create, fill in, review, find,
move and delete cards and to answer questions about progress ([PRODUCT.md](../../PRODUCT.md)
"AI and integrations"). The Model Context Protocol has two standard transports: stdio, where
the client starts the server as a local process, and Streamable HTTP for remote servers, which
the spec secures with OAuth 2.1. Claude on the web and on the phone reaches only remote servers.

## Options

1. Local only (stdio, on the desktop's collection): works offline, no server, no accounts; not
   reachable from the phone.
2. Remote only (on the sync server): reachable everywhere; needs the server, TLS and OAuth first.
3. **One tool layer, both transports**, local first.

## Decision

Option 3.

- **Crate `cardarang-mcp`** on the official Rust SDK (`rmcp`). Tools call the core's public API
  only, never SQL; inputs and outputs are typed (JSON Schema from the Rust types).
- **Stdio first**: `cardarang-mcp` opens the desktop's collection; `claude mcp add cardarang --
  cardarang-mcp` registers it. Changes are ordinary local edits and reach other devices by sync.
- **Several processes, one collection**: SQLite in WAL mode with a busy timeout, every tool call
  one transaction; the apps notice outside changes (`PRAGMA data_version`) and redraw.
- **Remote later**: the same tools over Streamable HTTP inside the sync server, behind OAuth 2.1
  as the MCP authorization spec requires, so Claude on the phone can use them.
- **Tools**: decks (list, create, rename, move, delete), cards (search by text, list drafts, get,
  create in batches, update, move, delete), media (attach a file), duplicates (does this front
  exist?), progress (counts, reviews per day, retention). Destructive tools are annotated as
  such; deletes are tombstones, so nothing an AI deletes is lost for good.
- Tool errors (a missing card, an empty front) are returned as tool results the model can read
  and correct; only protocol faults are protocol errors.

## Consequences

- Claude Code on the desktop can manage cards as soon as the stdio server exists.
- The phone gets AI access only with the sync server and its OAuth, a separate milestone.
- A tool's behaviour is tested in Rust against an in-memory collection, without a model.
