# Search

The **Search** box in the header finds pages, tables and rows by the words
in them.

- Click it, or press ++slash++ or ++ctrl+k++ (++cmd+k++ on a Mac) anywhere.
- Type a few words. Results appear as you type, in two groups: **Pages**
  (pages and tables) and **Rows**. Each shows a snippet with the words
  found.
- Press ++enter++ for the full results page, which pages through each
  group 10 at a time (**More pages**, **More rows**).

## What it finds

Search looks in:

- page and table **titles**;
- page **bodies** (the writing, for pages, tables and rows);
- a row's **text-like fields**: text, long text, email, URL, phone, and
  the names of single and multi select choices.

Results whose title matches come first.

It matches whole words, and the last word you type also matches the start
of a longer word, so `quill` finds "Quillfeather". Every word must be found. Up to
10 words are used. Capitals and punctuation do not matter.

It does not look in numbers, dates, people, links, comments or the names of
attached files.

## Only what you may see

Search shows only pages and rows you may open. Pages restricted away from
you, and rows of tables you cannot see, are never shown, named or counted.
Things in the trash are not found.

If search ever seems to miss something it should find, whoever looks after
the computer datum runs on can rebuild its index from the command line: `bin/rails search:rebuild` (see
[Command line](../reference/command-line.md)).
