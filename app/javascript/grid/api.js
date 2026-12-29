// JSON requests from the grid: the session cookie and the page's CSRF
// token. Every answer comes back as { ok, status, data, errors }, errors
// being sentences to show (the server's, or one of ours when it sent none).
const token = () => document.querySelector('meta[name="csrf-token"]')?.content

// A busy workspace (503: another write is holding the database) is asked
// again after a second, then two, before its sentence is shown. A read whose
// asker has gone (left answers true) is not asked, or asked again; a write is.
const BUSY_WAITS = [ 1000, 2000 ]

export async function send(method, url, body, { left } = {}) {
  if (left?.()) return { ok: false, status: 0, data: {}, errors: [] }
  for (const wait of BUSY_WAITS) {
    const answer = await sendOnce(method, url, body)
    if (answer.status !== 503) return answer
    await new Promise(resolve => setTimeout(resolve, wait))
    if (left?.()) return answer
  }
  return sendOnce(method, url, body)
}

async function sendOnce(method, url, body) {
  const options = { method, credentials: "same-origin", headers: { Accept: "application/json", "X-CSRF-Token": token() } }
  if (body instanceof FormData) {
    options.body = body
  } else if (body !== undefined) {
    options.headers["Content-Type"] = "application/json"
    options.body = JSON.stringify(body)
  }

  let response
  try {
    response = await fetch(url, options)
  } catch {
    return { ok: false, status: 0, data: {}, errors: [ "Not saved. Check the connection and try again." ] }
  }
  if (response.redirected) return { ok: false, status: 401, data: {}, errors: [ messageFor(401) ] }

  const data = response.status === 204 ? {} : await response.json().catch(() => ({}))
  const errors = response.ok ? [] : (data.errors?.length ? data.errors : [ messageFor(response.status) ])
  return { ok: response.ok, status: response.status, data, errors }
}

export const get = (url, options) => send("GET", url, undefined, options)

function messageFor(status) {
  if (status === 401) return "You are signed out. Sign in again in another tab, then try again."
  if (status === 404) return "This was deleted, or you can no longer change it."
  return "Something went wrong. Try again."
}
