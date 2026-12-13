import Testing

@testable import VACore

@Test func signatureIgnoresStoredSignature() throws {
  let unsigned = GraphSnapshot(zuid: testZuid, nodes: [], edges: [])
  let stored = GraphSnapshot(zuid: testZuid, nodes: [], edges: [], signature: "client-value")
  #expect(try stored.getSignature() == unsigned.getSignature())
  #expect(try unsigned.getSignature().count == 64)
}

@Test func unsignedSnapshotOmitsSignatureKey() throws {
  let text = try GraphSnapshot(zuid: testZuid, nodes: [], edges: []).toString()
  #expect(!text.contains("signature"))
}

@Test func storedSignatureRoundTrips() throws {
  let signed = GraphSnapshot(zuid: testZuid, nodes: [], edges: [], signature: "abc")
  let decoded = try GraphSnapshot.fromString(try signed.toString())
  #expect(decoded.signature == "abc")
}

@Test func missingSignatureDecodesAsNil() throws {
  let decoded = try GraphSnapshot.fromString("{\"zuid\": \"07XYzhBevNmAi0DdYDTzjL\", \"edges\": [], \"nodes\": []}")
  #expect(decoded.signature == nil)
}

private let testZuid = ZUID()
