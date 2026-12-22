# Agents: letting an assistant work in datum

An **agent** is a member of the workspace that a program acts as: Claude,
another AI assistant, or a script someone wrote for you. You make an agent
for yourself, give it a token, and paste that token into the assistant.
From then on the assistant can read and change your tables, as you could,
and everything it does is in the change log under its own name, marked as
yours: "Maya's assistant (agent of Maya Okafor)".

This page is for setting one up. Developers who are writing a program of
their own will find the details in [Agents and the API](../agents/index.md),
[MCP](../agents/mcp.md) and the [REST API](../API.md).

You need to be an editor or owner. Viewers cannot have agents.

## Making an agent

1. Open the **Account menu** (top right) and choose **Account**, then
   **Agents**.
2. Under **Add an agent**, give it a **Name** that says what it is, such as
   "Maya's assistant", and choose its **Role**. Press **Add agent**.

The role can be at most your own. Choose the lowest that does the job: a
**viewer** agent can read but change nothing, an **editor** agent can also
add and change rows, pages and fields.

## Giving it a token

The agent needs a **token**, a password for programs, to sign in.

1. Under **Tokens of** the agent, type a **Token name** for where it will be
   used, such as "Claude on my laptop". If it should stop by itself, fill in
   **Expires after** a number of days.
2. Press **Make a token**.

datum shows the token **once**, with **Copy token**. Below it, **Connect
an AI agent or CLI** opens ready-made text to paste, each with a **Copy**
button:

- **Claude Code (HTTP MCP)**: a command that connects Claude Code to your
  datum, with the token in it. Paste it into a terminal.
- **Codex / OpenCode / MCP JSON**: the same connection written as settings,
  for assistants that read an MCP settings file.
- **datum CLI**: the command that signs datum's own command line in. It
  asks for the token, so paste the token when it asks.
- **curl (workspace handbook)**: fetches the notes datum gives an assistant
  about your workspace.

Copy what you need before you leave the page. datum keeps only a
fingerprint of the token and cannot show it again; if you lose it, make a
new one and revoke the old.

Treat a token like a password: anyone holding it can do what the agent can.
Make a separate token for each place it is used, so you can stop one
without the others.

## What it can see and do

- **At most what you can.** Its role is never higher than yours, and if
  your role is lowered, so is the agent's.
- **Restricted pages** are closed to an editor or viewer agent unless the
  page's list names the agent itself; being on the list yourself is not
  enough. To let it into one, add the agent on that page's **Share**
  screen. An owner's agent with the owner role sees every page, as owners
  do.
- **"Me" means you.** A view filtered to a person field "is me" shows the
  agent your rows, so asking it about "My open jobs" gets your jobs.
- **Some things stay with people.** An agent cannot upload files, share
  pages, manage members, import files, restore from the trash or change
  the workspace's settings. The full list is in
  [What an agent cannot do](../agents/index.md#what-an-agent-cannot-do).

## Switching it off

On **Agents**:

- **Revoke**, beside a token, stops that token at once. The agent's other
  tokens keep working.
- **Deactivate**, beside the agent, stops the agent and every token it has,
  at once. **Reactivate** brings it back with the tokens that were not
  revoked or expired.

An agent also stops when you do: if you are deactivated or removed, so are
your agents. Owners see every member's agents on their own **Agents** page,
and can deactivate any of them.
