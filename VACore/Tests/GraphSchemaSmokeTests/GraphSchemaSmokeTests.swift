import Foundation
import JSONSchema
import Testing
@testable import VACore

// Smoke test for the JSON Schema validator against the hand-written graph
// document formats. Lives in its own target so the dependency is exercised
// without pulling it into the shipped VACore target.

private let repoRoot = URL(fileURLWithPath: #filePath)
  .deletingLastPathComponent() // GraphSchemaSmokeTests
  .deletingLastPathComponent() // Tests
  .deletingLastPathComponent() // VACore
  .deletingLastPathComponent() // repo root

private struct GraphDocument {
  let name: String
  let schemaPath: String
  let samplePath: String
}

private let documents = [
  GraphDocument(
    name: "tree",
    schemaPath: "graph/tree/schema.json",
    samplePath: "graph/tree/pancakes.json"),
  GraphDocument(
    name: "recipe",
    schemaPath: "graph/recipe/schema.json",
    samplePath: "graph/recipe/pancakes.json"),
]

private func validateDocument(_ document: GraphDocument) throws -> (schemaValid: Bool, sampleValid: Bool, diagnostics: String) {
  let schemaText = try String(contentsOf: repoRoot.appendingPathComponent(document.schemaPath), encoding: .utf8)
  let schema = try Schema(instance: schemaText)
  let metaResult = try schema.validateAgainstMetaSchema()

  let sampleText = try String(contentsOf: repoRoot.appendingPathComponent(document.samplePath), encoding: .utf8)
  let result = try schema.validate(instance: sampleText)

  var diagnostics = ""
  if !metaResult.isValid {
    let out = (try? metaResult.renderedOutput(level: .basic).serialized(options: .pretty)) ?? "(could not render)"
    diagnostics += "\nschema meta-validation: \(out)"
  }
  if !result.isValid {
    let out = (try? result.renderedOutput(level: .basic).serialized(options: .pretty)) ?? "(could not render)"
    diagnostics += "\nsample validation: \(out)"
  }
  return (metaResult.isValid, result.isValid, diagnostics)
}

@Test func embeddedSchemaMatchesRepoSchema() throws {
  let repoSchema = try String(contentsOf: repoRoot.appendingPathComponent("graph/tree/schema.json"), encoding: .utf8)
  #expect(RootedTree.embeddedSchemaText == repoSchema)
}

@Test func treeDocumentPasses() throws {
  let (metaValid, sampleValid, diagnostics) = try validateDocument(documents[0])
  #expect(metaValid, "tree schema meta-validation failed: \(diagnostics)")
  #expect(sampleValid, "tree sample failed: \(diagnostics)")
}

@Test func recipeDocumentPasses() throws {
  let (metaValid, sampleValid, diagnostics) = try validateDocument(documents[1])
  #expect(metaValid, "recipe schema meta-validation failed: \(diagnostics)")
  #expect(sampleValid, "recipe sample failed: \(diagnostics)")
}
