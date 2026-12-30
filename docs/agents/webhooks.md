# Webhooks

A **webhook** tells another program when rows change. When a row is added,
changed or deleted, datum sends a signed `POST` to a URL you choose, so the
program can act at once instead of asking over and over.

**Owners and editors** add and manage the workspace's webhooks: adding,
switching, deleting, the deliveries and **Send again**. Only an owner can
**Allow private addresses**. Editors can also send a webhook for one table
from a [rule](../guide/rules.md#webhooks-from-a-rule) ("call a webhook").

A webhook's deliveries carry what the member who added it may see. An
editor sees every webhook, also an owner's, but a table restricted away from
them is counted, not named.

## Adding a webhook

1. Press **Account** in the header, then **Webhooks**. (Owners also find it
   at the top of **Members**.)
2. Under **Add a webhook**, fill in:
    - **URL**: where datum sends, such as `https://example.com/hooks/datum`.
      Only `http` and `https`.
    - **Events**: `row.created`, `row.updated`, `row.deleted` (all ticked to
      start with).
    - **Tables**: **Every table**, or **Only these:** and tick them.
    - **Signing**: how datum signs what it sends. Leave **Datum** unless the
      receiving program asks for **Standard Webhooks** (see
      [Checking the signature](#checking-the-signature)). The webhook's page
      has no way to change this later: add a new webhook instead.
    - **Allow private addresses** (owners only): leave it off unless the
      program is on datum's own computer or network (see below).
3. Press **Add webhook**.

datum makes the webhook's **secret** and shows it **once**. Copy it into the
receiving program: it is how the program checks that a request really came
from datum.

## What datum sends

```
POST https://example.com/hooks/datum
Content-Type: application/json
X-Datum-Event: row.updated
X-Datum-Delivery: 41
X-Datum-Timestamp: 1764425000
X-Datum-Signature: sha256=5d0f…
```

These are the headers with **Datum** signing. The body is the same with either.

The body holds the event, the table, the row as the API reads it (for the
owner who added the webhook), the fields that changed with their old and
new values, who made the change (a member, an agent with its person, or a
public form), the delivery number and when it was sent. The full example is
in the [REST API reference](../API.md#webhooks).

Your receiver also gets a `row.updated` that nobody made directly: when
someone edits a row and that changes a lookup, rollup or formula on a
linked row, the linked row is sent too, with those fields in its changes.

Some changes send nothing: more than 500 rows of a table changing that way
at once, the daily update of `TODAY()` and `NOW()`, and a field deleted,
retyped or losing a choice. For those the
[events feed](../API.md#get-apiv1events) has a `field.updated` or
`field.deleted` for the table, or one or more `table.recalculated`: a large
recalculation is worked out in parts, and each part records its own event
with the rows that part changed. If your program keeps a copy of a table,
read the feed as well and read the table again on any of those. A restored row is `row.created` with `"restored": true`.

## Checking the signature

How to check depends on what you chose under **Signing**.

### Datum

`X-Datum-Signature` is `sha256=` and the hex HMAC-SHA256 of the request body,
keyed with the secret. Compute it the same way and compare; refuse anything
that does not match, is more than a few minutes old (`sent_at` in the body),
or has a `delivery` number you have seen before. In Ruby:

```ruby
expected = "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post)
ok = Rack::Utils.secure_compare(expected, request.headers["X-Datum-Signature"]) &&
     Time.iso8601(JSON.parse(request.raw_post)["sent_at"]) > 5.minutes.ago
```

### Standard Webhooks

[Standard Webhooks](https://www.standardwebhooks.com) is a format many
programs already know how to check. If the receiving program supports it, paste
in the secret, which starts `whsec_`, and there is nothing to write. datum
sends these headers in place of the `X-Datum-` ones, apart from
`X-Datum-Event`, which stays:

```
webhook-id: msg_41
webhook-timestamp: 1764425000
webhook-signature: v1,K5oZ…
```

To check it yourself, take `whsec_` off the secret and base64-decode the rest:
that is the key. Sign the `webhook-id`, a period, the `webhook-timestamp`,
another period and the request body, with HMAC-SHA256. `webhook-signature` is
`v1,` and the result in base64. Refuse anything that does not match, is more
than a few minutes old, or has a `webhook-id` you have seen before.

## Failures and retries

A delivery fails if the program answers anything but a `2xx` status
(redirects are not followed), or does not answer within 5 seconds. datum
then tries again after 1 minute, 5 minutes, 30 minutes, 2 hours, 6 hours and
12 hours, for up to a day.

Click a webhook in the list to see it. Its page shows:

- the last deliveries, newest first, each with every try and its status,
  and **Send again**;
- **Switch off** and **Switch on**;
- **Make a new secret** (the old one stops working; show the new one to the
  program);
- **Delete**.

A webhook whose deliveries have failed for a whole day is switched off and
says so, until an owner or editor switches it on again.

Each webhook gets at most 60 deliveries a minute, oldest first; the rest
wait their turn. A slow program holds up only its own webhook.

## Where a webhook may send

To stop a webhook reaching datum's own computer or private network by
surprise, datum refuses addresses there: loopback (127.0.0.1), private
ranges (10.x, 172.16–31.x, 192.168.x) and similar. The address is checked
when the webhook is saved and again before every send.

If the program is yours and runs on that network, an owner ticks **Allow
private addresses** for that webhook; an editor cannot. Some addresses are always refused, such as
169.254.x and the other addresses where cloud servers keep their secrets.

The complete list of refused ranges is in the
[REST API reference](../API.md#webhooks).
