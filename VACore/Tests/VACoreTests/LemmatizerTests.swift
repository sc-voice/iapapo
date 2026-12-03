import Foundation
import Testing
@testable import VACore

// The lemmatizer is a caller-side component: only `"en"` is mapped to an
// NLLanguage, everything else takes the explicit identity fallback.

@Test func cleanLowercasesAndCollapsesWhitespace() {
  let lemmatizer = Lemmatizer(lang: "en")
  #expect(lemmatizer.clean("  Hello,   WORLD! ") == "hello world")
}

@Test func cleanAppliesNFC() {
  let lemmatizer = Lemmatizer(lang: "en")
  // Decomposed "café" (e + combining acute) must normalize to composed.
  #expect(lemmatizer.clean("cafe\u{0301}") == "caf\u{e9}")
}

@Test func lemmatizesEnglishWord() {
  var lemmatizer = Lemmatizer(lang: "en")
  #expect(lemmatizer.lemmatize("suffering") == ["suffer"])
}

@Test func unknownWordFallsBackToTheWord() {
  var lemmatizer = Lemmatizer(lang: "en")
  // A token the tagger does not recognize keeps its own form.
  #expect(lemmatizer.lemmatize("zxqwv") == ["zxqwv"])
}

@Test func unsupportedLanguagePassesWordsThroughUnchanged() {
  var lemmatizer = Lemmatizer(lang: "pli")
  #expect(lemmatizer.lemmatize("Suffering,") == ["suffering"])
}

@Test func sqlDataIsSpacePadded() {
  var lemmatizer = Lemmatizer(lang: "en")
  #expect(lemmatizer.lemmatizeForSqlData("suffering") == " suffer ")
}

@Test func emptyTextProducesEmptyStream() {
  var lemmatizer = Lemmatizer(lang: "en")
  #expect(lemmatizer.lemmatize("") == [])
  #expect(lemmatizer.lemmatizeForSqlData("") == " ")
}

@Test func fileCacheRoundTripsNonIdentityEntries() throws {
  let cacheDir = NSTemporaryDirectory()
    + "lemmatizer-test-\(UUID().uuidString)"
  defer { try? FileManager.default.removeItem(atPath: cacheDir) }

  var first = Lemmatizer(lang: "en", cacheDir: cacheDir)
  #expect(first.lemmatize("suffering cat") == ["suffer", "cat"])
  first.saveCache()

  let file = cacheDir + "/en-lemmas.json"
  #expect(FileManager.default.fileExists(atPath: file))
  let content = try String(contentsOfFile: file, encoding: .utf8)
  // Identity mappings are skipped in the saved cache.
  #expect(content.contains("suffer"))
  #expect(!content.contains("cat"))

  // A fresh lemmatizer loads the saved cache.
  var second = Lemmatizer(lang: "en", cacheDir: cacheDir)
  #expect(second.lemmatize("suffering") == ["suffer"])
}

@Test func uncachedLemmatizerStillLemmatizes() {
  var lemmatizer = Lemmatizer(lang: "en", cachingEnabled: false)
  // With caching off, every call goes to the tagger and still gets the lemma.
  #expect(lemmatizer.lemmatize("suffering") == ["suffer"])
  #expect(lemmatizer.lemmatize("suffering cats") == ["suffer", "cat"])
}

@Test func concurrentCopiesLemmatizeIndependently() async {
  let lemmatizer = Lemmatizer(lang: "en")
  let inputs = ["suffering cats", "running dogs", "better mice", "went home"]
  let expected = [
    ["suffer", "cat"],
    ["run", "dog"],
    ["better", "mouse"],
    ["go", "home"],
  ]
  let results = await withTaskGroup(of: (Int, [String]).self) { group in
    for (index, input) in inputs.enumerated() {
      // Each task makes and mutates its own copy inside the closure, so no
      // mutable state is captured from the enclosing scope.
      group.addTask {
        var copy = lemmatizer
        return (index, copy.lemmatize(input))
      }
    }
    var collected = [[String]](repeating: [], count: inputs.count)
    for await (index, lemmas) in group {
      collected[index] = lemmas
    }
    return collected
  }
  #expect(results == expected)
}
