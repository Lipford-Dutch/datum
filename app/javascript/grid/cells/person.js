// A member, by name; one who has left is marked so.
function name(value, ctx) {
  if (value === null || value === undefined) return ""
  const member = ctx.members.get(value)
  if (!member) return ""
  return member.active ? member.name : `${member.name} (deactivated)`
}

export default {
  align: "start",
  editor: "person",
  draw(el, value, field, ctx) {
    el.textContent = name(value, ctx)
  },
  text: (value, field, ctx) => (value ? ctx.members.get(value)?.name || "" : ""),
  input: value => value ?? null
}
