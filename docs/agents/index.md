# Agents

An **agent** is a member that a program acts as: an AI assistant, a script,
or another app that reads and writes your data. It has its own name, its own
role and its own **tokens** (passwords for programs). Everything it does is
logged as the agent, marked with the person it belongs to: "Sync bot (agent
of Sam)".

Agents reach datum three ways, all with the same token and the same access
rules:

- [MCP](mcp.md), for AI assistants such as Claude Code and Codex;
- the [REST API](../API.md), for programs and scripts;
- [webhooks](webhooks.md), where datum tells a program when rows change.

## An agent's role

An agent has a role like a person: owner, editor or viewer. Three rules keep
it in check:

- **Its role is at most its person's.** An editor can add editor and viewer
  agents. If the person is demoted, their agents' roles are lowered with
  them.
- **Viewers have no agents.** Only owners and editors add agents and make
  tokens. A member made a viewer loses theirs at once: their agents are
  deactivated and their tokens revoked. A viewer who needs to read from a
  program can export a view to CSV.
- **It falls with its person.** If the person is deactivated, so are their
  agents, and their tokens stop working at once. If the person is
  [removed](../members/index.md#removing-a-member), their agents are removed
  and their tokens revoked.

[Restricted pages](../members/sharing.md) apply to an agent as to a person:
it sees a restricted page only if the page is shared with **the agent
itself**, not just with its person. To let an agent into a restricted page,
add the agent to the page's list.

Give an agent the lowest role that does its job. An agent that only reads
should be a viewer.

## Adding an agent

Owners and editors can add agents for themselves. A viewer's Agents page
says "Viewers cannot have agents".

1. Press **Account** in the header, then **Agents**.
2. Under **Add an agent**, give it a **Name** and a **Role**, and press
   **Add agent**.

Whoever looks after the computer datum runs on can also add one from the
command line, for any owner or editor, which prints a token straight away:

```sh
bin/datum agent add --name "Sync bot" --owner sam@example.com --role editor
```

(With Docker: `docker compose exec datum bin/datum agent add …`.)

## Making a token

An agent needs a token to sign in.

1. On **Agents**, find the agent. Under **Tokens of** the agent, give the
   token a **Token name** (where it will be used, such as "Laptop" or
   "Claude Code"), and if you want it to stop by itself, **Expires after**
   a number of days (1 to 3,650; blank for never).
2. Press **Make a token**.
3. Copy the token now, with **Copy token**. It starts `datum_`. datum shows
   it **once** and keeps only a fingerprint of it, so it cannot show it
   again.

Treat a token like a password: anyone holding it can do whatever the agent
can. Make one token per place it is used, so you can revoke one without the
others.

Each token is listed with when it was made, when it expires, and when and
from which address it was last used.

Only the agent's own person makes and revokes its tokens.

## Revoking a token or deactivating an agent

- **Revoke**, beside a token, stops that token at once.
- **Deactivate**, beside an agent, stops the agent and all its tokens at
  once. Its person can deactivate it, and so can any owner. **Reactivate**
  brings it back, with those of its tokens not revoked or expired.

Owners see every member's agents on their Agents page, so they can find and
deactivate any of them.

## What an agent cannot do

An agent never signs in to the web app, and a browser's sign-in never works
for the API or MCP. Through the API and MCP an agent cannot:

- upload **files** or set an attachment field (it can list them);
- **share** pages: restrict them, change who is on their list, or make a
  page's public link;
- manage **members**, roles or other agents;
- **import** files, export the whole workspace or back it up, or use the
  **trash** (it can move things to the trash, not restore them);
- change workspace settings.

It can write a page's body, make and change rules and webhooks, export a
view to CSV and switch a form's public link on or off, all within its
role.

Those are done by a person in the app. What each route can do is in the
[REST API](../API.md) reference; MCP offers a smaller set, listed on the
[MCP](mcp.md#tools) page.
