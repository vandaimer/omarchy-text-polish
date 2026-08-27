import QtQuick
import QtTest
import "../../TextPolishLogic.js" as Logic

TestCase {
  name: "TextPolishLogic"

  function test_tenseDiffKeepsSharedContext() {
    var original = "The group of friends was arguing about where they are going."
    var suggestion = "The group of friends was arguing about where they were going."
    var diff = Logic.computeDiff(original, suggestion)

    verify(diff.changed)
    compare(diff.originalPrefix, "The group of friends was arguing about where they ")
    compare(diff.originalChange, "are")
    compare(diff.originalSuffix, " going.")
    compare(diff.suggestionChange, "were")
  }

  function test_multiWordReplacement() {
    var diff = Logic.computeDiff("This is really very long.", "This is concise.")

    verify(diff.changed)
    compare(diff.originalPrefix, "This is ")
    compare(diff.originalChange, "really very long.")
    compare(diff.originalSuffix, "")
    compare(diff.suggestionChange, "concise.")
  }

  function test_insertAndDelete() {
    var insertion = Logic.computeDiff("Hello world", "Hello brave world")
    compare(insertion.originalChange, "")
    compare(insertion.suggestionChange, "brave ")

    var deletion = Logic.computeDiff("Hello brave world", "Hello world")
    compare(deletion.originalChange, "brave ")
    compare(deletion.suggestionChange, "")
  }

  function test_identicalText() {
    var diff = Logic.computeDiff("Already correct.", "Already correct.")

    verify(!diff.changed)
    compare(diff.originalChange, "")
    compare(diff.suggestionChange, "")
    compare(Logic.highlightedOriginal(diff, "Already correct."), "Already correct.")
  }

  function test_highlightEscapesUntrustedMarkup() {
    var original = "Use <old> & keep this"
    var suggestion = "Use <new> & keep this"
    var diff = Logic.computeDiff(original, suggestion)

    compare(
      Logic.highlightedOriginal(diff, original),
      "Use <u>&lt;old&gt;</u> &amp; keep this"
    )
  }

  function test_compactChange() {
    compare(Logic.compactChange("  two\n lines  ", "Empty"), "two lines")
    compare(Logic.compactChange("", "Nothing"), "Nothing")

    var longValue = new Array(110).join("x")
    compare(Logic.compactChange(longValue, "Empty").length, 94)
    verify(Logic.compactChange(longValue, "Empty").endsWith("…"))
  }

  function test_utf8LimitsDoNotSplitCharacters() {
    compare(Logic.utf8ByteLength("ação 🚀"), 11)

    var limited = Logic.utf8Prefix("a🚀b", 5)
    compare(limited.text, "a🚀")
    verify(limited.truncated)

    var complete = Logic.utf8Prefix("a🚀b", 6)
    compare(complete.text, "a🚀b")
    verify(!complete.truncated)
  }

  function test_viewStates() {
    compare(Logic.viewState("", false), "input")
    compare(Logic.viewState("Suggestion", false), "quick-fix")
    compare(Logic.viewState("Suggestion", true), "review")
    compare(Logic.viewState("   ", true), "input")
  }

  function test_modeMetadata() {
    compare(Logic.modeLabel("fix"), "Fix")
    compare(Logic.modeLabel("formal"), "Formalize")
    compare(Logic.suggestionTitle("shorten"), "CONCISENESS")
    compare(Logic.suggestionReason("fix", false), "Your text is already polished.")
  }

  function test_wordCount() {
    compare(Logic.wordCount(""), 0)
    compare(Logic.wordCount(" one\n two   three "), 3)
  }
}
