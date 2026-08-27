.pragma library

var MODE_INFO = {
  fix: {
    label: "Fix",
    title: "GRAMMAR",
    reason: "Grammar, spelling, punctuation, or agreement correction."
  },
  improve: {
    label: "Improve",
    title: "CLARITY",
    reason: "Clearer, more natural wording while preserving your voice."
  },
  shorten: {
    label: "Shorten",
    title: "CONCISENESS",
    reason: "A more direct version without unnecessary wording."
  },
  formal: {
    label: "Formalize",
    title: "TONE",
    reason: "A more professional tone with the same meaning."
  }
}

function modeInfo(mode) {
  return MODE_INFO[mode] || MODE_INFO.fix
}

function modeLabel(mode) {
  return modeInfo(mode).label
}

function suggestionTitle(mode) {
  return modeInfo(mode).title
}

function suggestionReason(mode, changed) {
  if (!changed) return "Your text is already polished."
  return modeInfo(mode).reason
}

function utf8Width(codePoint) {
  if (codePoint <= 0x7f) return 1
  if (codePoint <= 0x7ff) return 2
  if (codePoint <= 0xffff) return 3
  return 4
}

function utf8Prefix(value, byteLimit) {
  var text = String(value || "")
  var bytes = 0
  var index = 0
  while (index < text.length) {
    var codePoint = text.codePointAt(index)
    var units = codePoint > 0xffff ? 2 : 1
    var width = utf8Width(codePoint)
    if (bytes + width > byteLimit) break
    bytes += width
    index += units
  }
  return { text: text.slice(0, index), truncated: index < text.length }
}

function utf8ByteLength(value) {
  var text = String(value || "")
  var bytes = 0
  var index = 0
  while (index < text.length) {
    var codePoint = text.codePointAt(index)
    bytes += utf8Width(codePoint)
    index += codePoint > 0xffff ? 2 : 1
  }
  return bytes
}

function tokenize(value) {
  var matches = String(value || "").match(/\s+|[^\s]+/g)
  return matches || []
}

function computeDiff(originalValue, suggestionValue) {
  var originalText = String(originalValue || "")
  var suggestionText = String(suggestionValue || "")
  var original = tokenize(originalText)
  var suggestion = tokenize(suggestionText)
  var prefixLength = 0
  var suffixLength = 0

  while (prefixLength < original.length
         && prefixLength < suggestion.length
         && original[prefixLength] === suggestion[prefixLength])
    prefixLength++

  while (suffixLength < original.length - prefixLength
         && suffixLength < suggestion.length - prefixLength
         && original[original.length - 1 - suffixLength] === suggestion[suggestion.length - 1 - suffixLength])
    suffixLength++

  return {
    changed: originalText !== suggestionText,
    originalPrefix: original.slice(0, prefixLength).join(""),
    originalChange: original.slice(prefixLength, original.length - suffixLength).join(""),
    originalSuffix: original.slice(original.length - suffixLength).join(""),
    suggestionChange: suggestion.slice(prefixLength, suggestion.length - suffixLength).join("")
  }
}

function displayChange(value, emptyLabel) {
  var compact = String(value || "").trim().replace(/\s+/g, " ")
  return compact === "" ? emptyLabel : compact
}

function escapeHtml(value) {
  return String(value || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/\n/g, "<br>")
}

function highlightedOriginal(diff, originalText) {
  if (!diff.changed || diff.originalChange === "") return escapeHtml(originalText)
  return escapeHtml(diff.originalPrefix)
    + "<u>" + escapeHtml(diff.originalChange) + "</u>"
    + escapeHtml(diff.originalSuffix)
}

function wordCount(value) {
  var trimmed = String(value || "").trim()
  return trimmed === "" ? 0 : trimmed.split(/\s+/).length
}
