// What a web address, email address or phone number opens, or null. Only a
// web page (http or https), an email or a call: a value is whatever someone
// wrote, so nothing else (javascript: above all) becomes a link.
export function addressOf(type, value) {
  if (typeof value !== "string" || value.trim() === "") return null
  const text = value.trim()
  if (type === "url") {
    try {
      const url = new URL(text)
      return url.protocol === "http:" || url.protocol === "https:" ? url.href : null
    } catch {
      return null
    }
  }
  if (type === "email") return /^[^\s@<>"?&]+@[^\s@<>"?&]+$/.test(text) ? `mailto:${encodeURIComponent(text).replace("%40", "@")}` : null
  if (type === "phone") {
    const number = text.replace(/[^\d+*#,;]/g, "")
    return /\d/.test(number) ? `tel:${encodeURI(number).replace(/#/g, "%23")}` : null
  }
  return null
}

export const VERB = { url: "Open", email: "Email", phone: "Call" }
