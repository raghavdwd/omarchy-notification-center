// Pure helpers for the notification center: reading the shell's history
// defensively, search and the small bits of URL judgement the rows need.
.pragma library

var HISTORY_LIMIT = 5000

function bounded(value, max) {
  if (value === undefined || value === null) return ""
  return String(value).slice(0, max)
}

function normalise(raw) {
  var entry = raw && typeof raw === "object" ? raw : {}
  return {
    key: bounded(entry.key, 64),
    app: bounded(entry.app, 128),
    appIcon: bounded(entry.appIcon, 256),
    summary: bounded(entry.summary, 512),
    body: bounded(entry.body, 4096),
    source: bounded(entry.source, 256),
    groupKey: bounded(entry.groupKey, 256),
    image: bounded(entry.image, 512),
    code: bounded(entry.code, 64),
    link: bounded(entry.link, 2048),
    urgency: Number(entry.urgency) || 0,
    ts: Number(entry.ts) || 0
  }
}

// The shell writes history.json newest first; it is just a file on disk,
// so read it defensively.
function parseHistory(text) {
  var out = []
  try {
    var data = JSON.parse(String(text || "[]"))
    if (!Array.isArray(data)) return out
    for (var i = 0; i < data.length && i < HISTORY_LIMIT; i++) {
      var entry = normalise(data[i])
      if (entry.key) out.push(entry)
    }
  } catch (err) {}
  return out
}

function matches(entry, query) {
  var q = String(query || "").toLowerCase()
  if (!q) return true
  var haystack = entry.app + "\n" + entry.summary + "\n" + entry.body + "\n" + entry.source
  return haystack.toLowerCase().indexOf(q) >= 0
}

function safeUrl(value) {
  var url = String(value || "").trim()
  return /^https?:\/\/[^\s]+$/i.test(url) ? url : ""
}

// A source that names a site ("app.slack.com"), so a click can go there.
function hostOf(source) {
  var name = String(source || "").trim().toLowerCase()
  return /^[a-z0-9][a-z0-9.-]*\.[a-z]{2,}$/.test(name) ? name : ""
}
