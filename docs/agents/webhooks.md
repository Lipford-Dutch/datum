# Webhooks

A **webhook** tells another program when rows change. When a row is added,
changed or deleted, datum sends a signed `POST` to a URL you choose, so the
program can act at once instead of asking over and over.

Only **owners** add and manage the workspace's webhooks. Editors can send a
webhook for one table from a [rule](../guide/rules.md#webhooks-from-a-rule)
("call a webhook").

## Adding a webhook

1. Go to **Members**, then follow the **Webhooks** link at the top.
2. Under **Add a webhook**, fill in:
    - **URL**: where datum sends, such as `https://example.com/hooks/datum`.
      Only `http` and `https`.
    - **Events**: `row.created`, `row.updated`, `row.deleted` (all ticked to
      start with).
    - **Tables**: **Every table**, or **Only these:** and tick them.
    - **Allow private addresses**: leave it off unless the program is on
      datum's own computer or network (see below).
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

The body holds the event, the table, the row as the API reads it (for the
owner who added the webhook), the fields that changed with their old and
new values, who made the change (a member, an agent with its person, or a
public form), the delivery number and when it was sent. The full example is
in the [REST API reference](../API.md#webhooks).

Only rows written fire events. A value worked out again on its own (a
rollup changing because a linked row changed), the other side of a link,
and a field deleted or retyped do not. A restored row is `row.created` with
`"restored": true`.

## Checking the signature

`X-Datum-Signature` is `sha256=` and the hex HMAC-SHA256 of the request body,
keyed with the secret. Compute it the same way and compare; refuse anything
that does not match, is more than a few minutes old (`sent_at` in the body),
or has a `delivery` number you have seen before. In Ruby:

```ruby
expected = "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post)
ok = Rack::Utils.secure_compare(expected, request.headers["X-Datum-Signature"]) &&
     Time.iso8601(JSON.parse(request.raw_post)["sent_at"]) > 5.minutes.ago
```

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
says so, until an owner switches it on again.

Each webhook gets at most 60 deliveries a minute, oldest first; the rest
wait their turn. A slow program holds up only its own webhook.

## Where a webhook may send

To stop a webhook reaching datum's own computer or private network by
surprise, datum refuses addresses there: loopback (127.0.0.1), private
ranges (10.x, 172.16–31.x, 192.168.x) and similar. The address is checked
when the webhook is saved and again before every send.

If the program is yours and runs on that network, tick **Allow private
addresses** for that webhook. Some addresses are always refused, such as
169.254.x (where cloud servers keep their secrets).

The complete list of refused ranges is in the
[REST API reference](../API.md#webhooks).
