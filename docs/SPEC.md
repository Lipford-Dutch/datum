# datum v1 — Spec

What v1 must do, from the point of view of the people using it. The decisions
behind it, the architecture, the data model and the milestones are in
`PLAN.md`; this file does not repeat them. Terms are from `../CONTEXT.md`.

## Problem statement

A small team's working data (customers, jobs, tasks, stock, requests) ends up
in spreadsheets that drift apart, or in a hosted tool that charges per seat and
keeps the data on someone else's servers. The spreadsheet cannot say "this job
belongs to that customer", cannot show the same rows as a board or a calendar,
and has no record of who changed what. The hosted tools can, but the team does
not own the install, cannot run it on its own machine, and pays more as it
grows. Other programs and agents the team uses have no simple, safe way to
read and write that data either.

## Solution

One web app the team runs itself. It opens to a tree of pages. A page holds
writing; a table is a page that holds rows; every row opens as a page of its
own. Fields are typed, rows link to rows in other tables, and values can be
looked up, rolled up and computed with spreadsheet-style formulas. Each table
can be seen as a grid, a board, a calendar or a form. Changes from other
people appear without a refresh, every change is logged, and anything deleted
can be brought back for 30 days. Other programs reach the same data through
an API, webhooks and an MCP server, with agents as named members.

## User stories

**Owner (sets it up)**
1. As the owner, I want the first visit to a fresh install to create my account, so that setup needs no command line.
2. As the owner, I want to invite people by link and give each a role (owner, editor, viewer), so that the right people can change things.
3. As the owner, I want to change a member's role, deactivate them (which I can undo) or remove them for good, so that leavers lose access at once while what they did keeps their name.
4. As the owner, I want to download a backup of the whole workspace in the app, and restore it with a command on the server, so that a dead disk is not the end of our data.
5. As the owner, I want to export everything as plain files, so that we are never locked in.
6. As the owner, I want a sample workspace I can look at and delete, so that I can see what the tool does before building my own.

**Editor (does the work)**
7. As an editor, I want to create, rename, nest, reorder and move pages in a sidebar tree, so that the workspace is organised the way we think.
8. As an editor, I want to write in a page with headings, lists, links, images and files, so that notes live beside the data they explain.
9. As an editor, I want to create a table and add, rename, retype, reorder and delete fields, so that the table fits our work.
10. As an editor, I want retyping a field to tell me what will not convert before it happens, so that I do not lose values by surprise.
11. As an editor, I want to scroll, arrow around and type into a grid of thousands of rows without waiting, so that it feels like a spreadsheet.
12. As an editor, I want to copy and paste cells and ranges, including from Excel, so that moving data in is quick.
13. As an editor, I want an editor that suits each field type (a date picker, a list of options, a tick box), so that I cannot enter nonsense.
14. As an editor, I want to link a row to rows in another table and see the link from both sides, so that a deal knows its customer and a customer shows its deals.
15. As an editor, I want lookup and rollup fields, so that a deal can show its customer's industry and a customer the total value of the deals it has won.
16. As an editor, I want to write a formula with field names in braces, so that a row can compute its own margin.
17. As an editor, I want a formula mistake explained in a sentence with its position, so that I can fix it without help.
18. As an editor, I want an empty input to give an empty result, not an error, so that a new row does not look broken.
19. As an editor, I want to open any row as a page with its fields and a body, so that a job can carry its notes and photos.
20. As an editor, I want to save views with their own filters, sorts, grouping and visible fields, so that each person sees the slice they need.
21. As an editor, I want a board where I drag cards between columns, so that changing a status is one move.
22. As an editor, I want a calendar where I drag a row to another day, so that rescheduling is one move.
23. As an editor, I want a form that creates a row, and a public link to it, so that customers and field staff can send us data without an account.
24. As an editor, I want to put a view of a table inside a page, so that a project page shows its own tasks.
25. As an editor, I want to see someone else's edit appear while I look at the table, so that we do not work from stale data.
26. As an editor, I want two people editing different cells of one row to both keep their change, so that nobody silently overwrites a colleague.
27. As an editor, I want to comment on a row or page and @mention a colleague, so that the discussion stays with the thing discussed.
28. As an editor, I want to see who changed which field, from what, to what, and when, so that I can trust and correct the data.
29. As an editor, I want deleted pages, tables and rows to sit in a trash for 30 days, so that a slip is not a loss.
30. As an editor, I want to restrict a page to named members, and have everything under it follow, so that private things stay private.
31. As an editor, I want to share a page by a read-only public link and switch the link off later, so that a client can look without an account.
32. As an editor, I want to import a CSV or Excel file into a new table with sensible field types guessed, so that I do not start from nothing.
33. As an editor or a viewer, I want to export any view I can see to CSV, so that I can hand data to someone outside.
34. As an editor, I want one search box that finds pages and rows I am allowed to see, so that I can get to a thing by remembering a word in it.
35. As an editor, I want a rule such as "when Status becomes Done, notify Sam", so that routine follow-ups happen without me.
36. As an editor, I want to use it on my phone to look things up, change a field, fill a form and move a card, so that I can work away from a desk.

**Viewer**
37. As a viewer, I want to read every page I have access to and comment on it, changing nothing else and with no agents of my own, so that I can be kept informed and join the discussion safely.
38. As a viewer, I want controls I cannot use to be absent, not broken, so that the tool is not confusing.

**Agent or other program**
39. As an agent, I want my own name, role and token, so that my changes are logged as mine and limited like anyone's.
40. As a program, I want to list, read, create, update and delete rows over HTTP with filters and sorts, so that other tools can use datum as their data.
41. As a program, I want a signed webhook when a row is created, changed or deleted, so that I can react without polling.
42. As an agent, I want MCP tools for the same actions, so that I can work in datum from a chat.
43. As a program, I want a clear refusal (401, 403, 404, 422 with a sentence) when I ask for something I may not have or send bad data, so that I can correct myself.

**Things that must hold when it goes wrong**
44. A request without access never reveals whether the page exists.
45. A public form cannot be used to flood a table.
46. A rule cannot set itself off forever.
47. A failed webhook is retried and its failures are visible to owners and editors.
48. A formula that would loop is refused when saved, naming the fields in the loop.
49. An import with bad rows imports the good ones and reports the bad ones by line.

## Implementation decisions

All in `PLAN.md`: §2 decisions, §4 architecture and the formula language, §5
data model, §6 API and MCP contract. ADR 0001 (rows are pages with JSON
values) and ADR 0002 (own formula engine) are binding.

## Testing decisions

Test what a member or a program can observe, at the highest seam that shows it.

| Seam | What it proves | How |
|---|---|---|
| `Formula.compile(text, fields:)` then `evaluate(values)` | The language: every operator, function, blank rule and error message | Plain Minitest tables of input and expected output; no Rails |
| The one write path for rows | Validation per field type, the change log, recalculation, link bookkeeping, access | Model tests; every caller (UI, API, MCP, form, rule, import) is then tested only for reaching it |
| The one access check | Roles, shares, inheritance, public links, trash | One test file with a table of member, page and expected answer |
| HTTP, as a member or with a token | Each user story's outcome and each refusal | Controller and integration tests |
| A real browser | The grid, drag on board and calendar, the editor, live updates between two sessions | Rails system tests in headless Chrome, kept few |
| `scripts/accept.sh` | The whole thing from a clean clone | The gate, then live checks against a running app on a scratch port; by M15 it builds the demo workspace through the API |

No test asserts private structure (a method was called, a column exists). A
test that would still pass with the feature removed is not a test.

## Out of scope

`PLAN.md` §3, rows marked Later.

## Open questions

`PLAN.md` §9. None blocks a milestone.
