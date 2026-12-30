# When something is wrong

Find what you see on the left, and go to that part of the page. The first
parts are for anyone who uses datum. The ones under
[For whoever runs datum](#for-whoever-runs-datum) need the computer it runs on.

| What you see | Go to |
|---|---|
| You cannot sign in, or a link you were sent does not work | [Signing in](#signing-in) |
| "Not saved", or "You are signed out" | [A change was not saved](#a-change-was-not-saved) |
| "This page isn't here", or a row or button is missing | [Something is missing](#something-is-missing) |
| A cell says **Error**, or an import left blanks | [A value is wrong or blank](#a-value-is-wrong-or-blank) |
| A rule or a webhook did nothing | [A rule or webhook did not run](#a-rule-or-webhook-did-not-run) |
| datum does not open at all | [datum does not open](#datum-does-not-open) |
| The desktop app has stopped or cannot connect | [The desktop app](#the-desktop-app) |

## Signing in

**"That email and password do not match an active member."** Check the email
first: it must be the one you joined with. If you have forgotten the password,
ask an owner for a [reset link](members/index.md#resetting-a-password). If the
password is right, ask an owner whether your account has been deactivated.

**"Too many attempts. Try again in a few minutes."** Wait three minutes, then
try once more. If this happens to your whole team at once, see
[Everyone is told "Too many attempts"](#everyone-is-told-too-many-attempts).

**"This invite link no longer works".** An invite works once, for 7 days, and an
owner can cancel it. Ask for a new one. A reset link also works once, for 24
hours.

**You are the only owner and cannot sign in.** Set a new password from the
command line: see [A lost owner password](INSTALL.md#a-lost-owner-password).

## A change was not saved

datum says so beside the title, the row or the grid. Leave the page open until
it says **Saved**: what you typed may be only there.

| It says | Do this |
|---|---|
| "Not saved. Check the connection and try again." | Check that other pages of datum open, then make the change again. |
| "Not saved: you are signed out." or "You are signed out." | Sign in again in **another tab**, come back to this one, and make the change again. |
| "Someone else changed this page while you were writing." | Choose whose text to keep: see [If someone else edits at the same time](guide/writing.md#if-someone-else-edits-at-the-same-time). |
| A file "is larger than 25 MB, the most this workspace takes." | Use a smaller file, or ask whoever runs datum to raise [`DATUM_MAX_UPLOAD_MB`](INSTALL.md#settings). |
| "The disk datum stores its data on is full." | Tell whoever runs datum: see [When the disk is full](INSTALL.md#when-the-disk-is-full). |
| A page titled "That change was not saved" | Go back, reload the page and try again. |

**You made a mistake.** In a grid, press ++ctrl+z++ (++cmd+z++ on a Mac). To see
what a row held before, open it and read its **Activity**. Deleted pages and
rows are in the [Trash](guide/trash.md).

## Something is missing

**"This page isn't here, or you no longer have access to it."** The page was
moved or deleted, or you are not on its list. datum does not say which. An
owner can look in the [Trash](guide/trash.md) or check
[who the page is shared with](members/sharing.md).

**A row is missing from a table.** The view you are on may leave it out.

1. Look at the **Filter** button. A number beside it, such as **Filter: 1**,
   means some rows are hidden.
2. If a bar beside it ends in **Only for you**, press **Reset** to drop your
   own changes.
3. Open another view, such as **All rows**, or look for the row with
   **Search**.

**A field is missing.** Press **Fields** above the grid: **Fields: 2 hidden**
means two are not ticked. On a phone, some things are not shown: see
[On a phone](guide/phone.md).

**A button this guide names is not there.** datum shows only the buttons your
role may use. See the [Roles reference](members/roles.md).

**"This browser is too old for datum".** Update the browser, or use a current
Chrome, Edge, Firefox or Safari.

## A value is wrong or blank

**A cell says Error.** Click it to read why. The usual reasons are dividing by
zero and a field that was deleted. See
[Mistakes in formulas](guide/formulas.md#mistakes).

**It says "2 rows you cannot see".** The value comes from a table you may not
open. See [Values you cannot see](guide/formulas.md#values-you-cannot-see).

**An import left some cells blank.** Those values did not fit their field. Press
**Download the report** on the table for each one and the reason. If an import
into an existing table stopped part way, count the rows it added before you try
again, or you will add them twice. See
[Import and export](guide/import-export.md).

**"Today" or a time is wrong.** An owner sets the workspace's time zone on
**Workspace**, in the account menu. See
[Settings](reference/settings.md#in-the-app).

## A rule or webhook did not run

**A rule.** Open the table, press **Rules** and click the rule.

1. If it is switched off, the page says why. Put that right, then press **Save
   rule**, which switches it on again.
2. Read **Last runs**. Each run says what happened: Waiting, Running, Ran,
   Skipped or Failed.
3. To try it, use **Run now on a row**.

**A webhook.** Open it under **Webhooks** in the account menu. Its page lists
the last deliveries with the answer to each try. When the other program works
again, press **Send again**. A webhook that failed for a whole day is switched
off; press **Switch on**. See
[Failures and retries](agents/webhooks.md#failures-and-retries).

**Everything stopped after a restore.** That is on purpose. See
[Turning webhooks and rules' calls back on](getting-started/backup.md#turning-webhooks-and-rules-calls-back-on).

**A program or agent gets "This API token does not work".** The token was
revoked or has expired, or its agent was deactivated. The person the
agent acts for makes a new token: see [Agents](agents/index.md#adding-an-agent-and-its-tokens).

## For whoever runs datum

Type these commands in a terminal, in the `datum` folder (the one with
`compose.yml`).

### datum does not open

1. See whether it is running:

    ```sh
    docker compose ps
    ```

    - **(healthy)**: datum is running. Go to step 3.
    - **(health: starting)**: wait a minute and look again.
    - Nothing in the list, or **Restarting**: go to step 2.

2. Start it, and read what it says:

    ```sh
    docker compose up -d
    docker compose logs --tail 50 datum
    ```

    | The message | What to do |
    |---|---|
    | The port is already in use (from `up`) | Another program has port 3000. Set another one, such as `DATUM_PORT=3002`, in `.env`. |
    | The network's address range overlaps another (from `up`) | Set a different `DATUM_SUBNET` in `.env`, and `DATUM_TRUSTED_PROXIES` to match: see [Settings](INSTALL.md#settings). |
    | "datum cannot start: DATUM_URL is …" | Write the whole address in `.env`, such as `https://datum.example.com`. |
    | "datum cannot start: DATUM_TRUSTED_PROXIES names …" | Use an address, a range or `loopback` in `.env`. |
    | A restore was stopped before it finished | Follow [If a restore was stopped part way](getting-started/backup.md#if-a-restore-was-stopped-part-way). |

    Run `docker compose up -d` again after you change `.env`.

3. If it is healthy but does not open in a browser:

    - Use the right address: <http://localhost:3000> on that computer, or
      `http://<its address>:3000` from another. If you changed `DATUM_PORT`,
      use that number.
    - **Another computer cannot reach it.** With `DATUM_PORT=127.0.0.1:3000`,
      only the computer itself can. That is right behind a proxy or tunnel, and
      then people open the proxy's address.
    - **An empty page, or the browser's own "403" page.** Once `DATUM_URL` is
      set, datum answers only at that address. Open that one. The log says
      "Blocked hosts" and the address that was tried.

### Everyone is told "Too many attempts"

datum counts sign-in tries by the visitor's address. Behind a proxy or tunnel
that datum does not know about, everyone seems to come from one address. Set
`DATUM_TRUSTED_PROXIES`, and check it as
[Putting it behind HTTPS](INSTALL.md#putting-it-behind-https) shows.

### "Something went wrong"

datum met an error it did not expect. The reason is in its log:

```sh
docker compose logs --since 10m datum
```

If it began after an update, do not start the older version on your data. Follow
[Going back](getting-started/updating.md#going-back), which restores the backup
first.

### A backup or restore fails

See [Backup and restore](getting-started/backup.md), which says what to do for
each message.

## The desktop app

**It says the local server stopped.** Press **Retry**. It starts the server again
and takes you back to the page you were on.

**It cannot connect to your team's server.** Open the same address in a web
browser. If it does not open there either, the trouble is with the server or
the network. If it does, choose **Switch Server…** in the app and check the
address you saved. It must start with `https://`, unless it is `localhost` or
`127.0.0.1`.

**You need to see what happened.** The app writes a log, `logs/desktop.log`, in
[its data folder](DESKTOP.md#where-the-app-keeps-its-data).

## Still stuck?

Search the [issues on GitHub](https://github.com/Lipford-Dutch/datum/issues), or
open a new one. Say:

- what you did, what you expected and what you saw, with the exact words;
- your version of datum, which is at the foot of the account menu;
- whether you use Docker or the desktop app, and on which system.

Issues are public. Leave out names, addresses, passwords, tokens and links, and
read through a log before you paste any of it.
