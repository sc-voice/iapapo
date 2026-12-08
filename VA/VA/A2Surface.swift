import A2UICore
import A2UISwiftUI
import BasicCatalogSwiftUI
import OrderedJSON
import SwiftUI

/// Renders the embedded ingredient surface with the A2UI basic catalog.
///
/// The messages are processed once in `init`, so the surface exists before the
/// body first runs. No network or storage is involved.
struct A2Surface: View {
  /// The surface ID used by ``ingredientMessages``.
  static let surfaceID = "ingredientView"

  private let processor: MessageProcessor

  init() {
    let processor = MessageProcessor(catalogs: BasicCatalogImplementation.allCatalogs)
    if let data = Self.ingredientMessages.data(using: .utf8),
      let payload = try? JSONDecoder().decode(JSONValue.self, from: data)
    {
      processor.process(payload: payload)
    }
    self.processor = processor
  }

  var body: some View {
    VStack {
      if let viewModel = processor.surfaceGroupModel.surfacesMap[Self.surfaceID] {
          Surface.makeWithBasicCatalogs(viewModel: viewModel)
        .border(Color.red)
        .padding()
      } else {
        Text("No A2UI surface loaded.")
          .foregroundStyle(.secondary)
      }
    }
    .border(Color.green)
  }

  /// The ingredient list as a v1.0 A2UI message array.
  static let ingredientMessages = """
    [
      { "version": "1.0", "createSurface": { "surfaceId": "ingredientView",
        "catalogId": "https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json",
        "sendDataModel": true } },
      { "version": "1.0", "updateComponents": { "surfaceId": "ingredientView", "components": [
        { "id": "root", "component": "Card", "child": "i8tColumn" },
        { "id": "i8tColumn", "component": "Column", "children": ["i8tTitle", "i8tList"], "align": "stretch" },
        { "id": "i8tTitle", "component": "Text", "text": "### Ingredients" },
        { "id": "i8tList", "component": "List", "children": { "componentId": "i8tRow", "path": "/ingredients" } },
        { "id": "i8tRow", "component": "Row", "children": ["i8tName", "i8tAmount"] },
        { "id": "i8tName", "component": "Text", "text": { "@path": "name" } },
        { "id": "i8tAmount", "component": "Text", "text": { "@path": "amount" } }
      ] } },
      { "version": "1.0", "updateDataModel": { "surfaceId": "ingredientView", "value": {
        "ingredients": [
          { "name": "Flour", "amount": "2 cups" },
          { "name": "Eggs", "amount": "3" },
          { "name": "Milk", "amount": "1 cup" }
        ]
      } } }
    ]
    """
}
