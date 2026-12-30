# Rules

A **rule** does one thing when something happens to a row of a table: "When
Status becomes Done, notify Sam". Each rule has one **trigger** (the "when")
and one **action** (the "then"). For anything larger, a rule can call a
webhook and let another program take over.

Rules belong to one table. Open the table and press **Rules** among its
buttons. You need to be able to edit the table: viewers do not see the
button.

## Adding a rule

Under **Add a rule**, build the sentence:

**When** one of:

| Trigger | Fires when | You choose |
|---|---|---|
| **a row is added** | A row is added to the table, by anyone or anything | Nothing more |
| **a field changes to a value** | A change makes the condition true, such as Status *becomes* Done. It does not fire again while the value stays so | The field, how it changes (becomes, becomes more than, is filled in, comes to contain…), and the value |
| **a date arrives** | A row's date field reaches the day, or a number of days **before** or **after** it | The days (0 to 365), before or after, and the date field |

A date rule is checked every hour, and fires once per row for each date
the row holds. It does not fire for dates already past when the rule is
made.

**Then** one of:

| Action | Does | You choose |
|---|---|---|
| **set a field** | Sets a field of the same row | The field, and the value (or nothing, to clear it) |
| **notify a member** | Sends a [notification](comments.md#notifications) | A member, or a person field of the row (to notify whoever it names), and a **Message** |
| **call a webhook** | Sends the rule and the row to a URL, signed | The **URL** |

A message can include the row's values: put a field's name in braces, such
as `{Name} is done`. A member who may not see the row is not notified.

Optionally give the rule a **Name**; without one it is shown as its
sentence. Press **Add rule**.

## Who a rule acts as

A rule acts with the access of the member who made it, or who last saved
it. Its changes are logged as "Rule:" and the rule's name. If that member
is deactivated, or the member it notifies is, the rule is switched off and
says why. If the maker loses access to a row, the rule's action on it fails.

## Looking after a rule

Click a rule in the list to open it. There you can:

- **Switch off** and **Switch on** the rule;
- **Run now on a row**: choose a row and press **Run now** to do the action
  for that row at once, whatever the trigger, even while the rule is off. A
  good way to try it;
- read **Last runs**: the last 50 runs, newest first, each with its row and
  what happened (Waiting, Running, Ran, Skipped, Failed). Runs are kept for
  30 days;
- **Change the rule** and **Save rule**. Saving switches it on again and
  makes it act with your access;
- **Delete** it.

## Safety limits

Rules cannot run away:

- **Runs an hour, at most** (10,000 unless you choose, 1 to 100,000): runs
  past this in an hour are skipped and counted.
- A chain of rules setting each other off stops after 5 steps.
- A rule that fails 20 times in a row is switched off.
- A table can have at most 100 rules.
- A rule is switched off, saying why, when a field it names is deleted or
  retyped, or a choice it uses is removed. Choose again and save it to
  switch it on.

An action runs at least once: after a crash a run may be done again, but
each run notifies, or sends its webhook, only once.

## Webhooks from a rule

A "call a webhook" rule sends a signed POST to its URL, and tries again if it
fails, like the workspace's [webhooks](../agents/webhooks.md). The rule gets
its own signing secret, shown once when you save it.

Under **Signing**, leave **Datum** unless the receiving program asks for
**Standard Webhooks**. Changing a rule from Datum to Standard Webhooks makes a
new secret, so give the receiving program the new one. See
[Checking the signature](../agents/webhooks.md#checking-the-signature).

Addresses on datum's own computer or its private network are refused. An
owner can tick **Allow private addresses** for a rule; an editor cannot.

After a [restore](../getting-started/backup.md#turning-webhooks-and-rules-calls-back-on)
a rule's webhook calls are held: each run is skipped and says why. A rule
made after the restore is not held. Press **Turn calls back on** on the rule's page to call again.
Whoever may change the rule may press it; if it may reach private addresses,
only an owner may.

!!! note "Not yet"
    - A rule has exactly one trigger and one action, with no conditions or
      steps. Use a webhook to hand anything larger to another program.
    - Rules cannot send email to outside addresses.
