import Foundation

enum EmbeddedWebSource: Equatable {
  case url(URL)
  case html(document: String, baseURL: URL?)

  static let fallbackMessage = "couldn’t load the official embed. open the original link in your browser."
  static let fallbackCSS = """
    .linkstr-embed-fallback {
      box-sizing: border-box;
      min-height: 220px;
      display: grid;
      place-items: center;
      padding: 24px;
      color: \(LinkstrTheme.secondaryTextCSS);
      text-align: center;
      font: -apple-system-body;
    }
    """

  var usesManagedHTMLDocument: Bool {
    if case .html = self { return true }
    return false
  }
}
