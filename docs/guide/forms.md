# Forms

A **form** is a view that adds one row to a table. Members fill it in inside
datum. Switch on its **public link**, and anyone holding the link can fill it
in too, without an account: customers sending an enquiry, staff on the road.

![The sample workspace's New lead form: a title, a short introduction, and two questions, what can we help with and how to reach you](../assets/screens/new-lead-form.png)

## Making a form

1. Open the table, open **+ Add view** after the view tabs, and press **Add a form**.
2. The new form view opens. Below the form, open **Form settings**.

A new form shows every field a form can take, in the table's order. Fields
set or worked out by datum (autonumber, created and updated time, lookups,
rollups, formulas) are never on a form.

## Form settings

Editors and owners see **Form settings** below the form (on a larger
screen). Each part saves on its own.

**The texts**, saved with **Save the form's texts**:

- **Title**: shown at the top. Left empty, the form uses the view's name.
- **Introduction**: a few lines under the title.
- **Message after sending**: shown once the form is sent. Left empty, it is
  "Thank you. Your answers have been sent."
- **The public form takes files**: lets strangers attach files (at most 3,
  10 MB each: images, PDFs and text). Off unless you tick it.

The title and labels can be up to 200 characters; the introduction, the
message and each help text up to 2,000.

**Fields on the form**: each field on the form has its own settings. Open
one to set:

- **Label**: what the form asks, such as "What needs doing?" instead of the
  field's name.
- **Help text**: a line under it.
- **Required**: the form cannot be sent without it.

Press **Save** for that field. **Move up** and **Move down** change the
order; **Take off** removes the field from the form. Fields that are not on
the form are listed under **Not on the form**, each with **Put on the
form**.

**What a stranger sees through the link** shows the public form exactly as
it will look.

## Filling in a form

Members who may edit the table open the form view, fill it in, and press
**Send**. The row is added and the form offers **Send another**.

If something is wrong (a required field empty, text in a number field), the
form is not sent and says what to change beside each field. Files are not
kept when a form is not sent: choose them again.

Viewers see the form but cannot send it: "Only members who may edit Deals can
send this form."

## The public link

At the end of **Form settings**, under **Public link**, press **Switch on a
public link**. datum shows the link once, with a copy button: send it to
whoever should fill the form in.

- Anyone holding the link sees the form and nothing else: no sidebar, no
  member names, no other rows.
- Rows they send are logged as "Public form:" and the view's name.
- **Make a new link** stops the old link at once and makes another.
- **Switch it off** stops the link.

Someone who opens a link that has been switched off or replaced sees "This
link is no longer available.", and is asked to get a new link from whoever
sent it.

A public form leaves out some fields, even when they are on the form:

- **person** fields, which would list your members;
- **link** fields, which would show another table's rows;
- **attachment** fields, unless the form takes files.

A form whose table is **restricted** (see
[Restricted pages and sharing](../members/sharing.md)) has its public link
off: the link opens nothing until the table is open to every member again.
The settings say so.

### Limits on a public form

So that nobody can flood a table through a public link:

- one address may try to send a form 10 times in 10 minutes;
- one form adds at most 100 rows in 10 minutes, from everyone together;
- a sending is at most 1 MB, plus its files;
- every page through a public link is limited to 300 requests a minute from
  one address, and 600 a minute through one link.

Past a limit, the sender sees "Too many forms sent. Try again in a few
minutes." Robots that fill in a hidden field are thanked and ignored.

## Forms in a page

A form view can be [placed in a page's body](writing.md#showing-a-table-inside-a-page),
so a page about a process can carry its own request form.
