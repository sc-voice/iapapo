import Foundation

/// A condition a node either meets or does not. `InMemoryGraph` evaluates any
/// `NodeFilter`. Stores that compile filters, such as SQL and Cypher, accept
/// only a `PredicateGraph`. See doc 07Xb7O (findNodes and PredicateGraph).
public protocol NodeFilter: Sendable {
  /// Whether `dataNode` meets this condition. Synchronous: it reads only the
  /// node and the filter's own state, never a graph.
  /// - Parameter dataNode: a node of the graph being searched.
  func matchesNode(dataNode: Node) -> Bool
}

/// Options for `findNodes(filter:options:)`. Results are always in ascending
/// `zuid` order; `limit` keeps the first N in that order.
public struct FindNodesOptions: Codable, Equatable, Sendable {
  /// The most nodes to return. `nil` means no limit. Zero returns no nodes.
  /// A negative value makes `findNodes` throw `FindNodesError.negativeLimit`.
  public let limit: Int?

  public init(limit: Int? = nil) {
    self.limit = limit
  }
}

/// Errors thrown by `findNodes(filter:options:)`.
public enum FindNodesError: Error, Equatable {
  /// `FindNodesOptions.limit` was negative.
  case negativeLimit(Int)
}
