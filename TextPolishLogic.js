.pragma library

function modeLabel(mode) {
  if (mode === "improve") return "Improve"
  if (mode === "shorten") return "Shorten"
  if (mode === "formal") return "Formalize"
  return "Fix"
}

function suggestionTitle(mode) {
  if (mode === "improve") return "CLARITY"
  if (mode === "shorten") return "CONCISENESS"
  if (mode === "formal") return "TONE"
  return "GRAMMAR"
}

function suggestionReason(mode, changed) {
  if (!changed) return "Your text is already polished."
  if (mode === "improve") return "Clearer, more natural wording while preserving your voice."
  if (mode === "shorten") return "A more direct version without unnecessary wording."
  if (mode === "formal") return "A more professional tone with the same meaning."
  return "Grammar, spelling, punctuation, or agreement correction."
}

function utf8Prefix(value, byteLimit) {
  var text = String(value || "")
  var bytes = 0
  var index = 0
  while (index < text.length) {
    var codePoint = text.codePointAt(index)
    var units = codePoint > 0xffff ? 2 : 1
    var width = codePoint <= 0x7f ? 1 : (codePoint <= 0x7ff ? 2 : (codePoint <= 0xffff ? 3 : 4))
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
    bytes += codePoint <= 0x7f ? 1 : (codePoint <= 0x7ff ? 2 : (codePoint <= 0xffff ? 3 : 4))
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

function compactChange(value, emptyLabel) {
  var compact = String(value || "").trim().replace(/\s+/g, " ")
  if (compact === "") return emptyLabel
  return compact.length > 96 ? compact.slice(0, 93) + "…" : compact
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

function viewState(resultText, reviewExpanded) {
  if (String(resultText || "").trim() === "") return "input"
  return reviewExpanded ? "review" : "quick-fix"
}
