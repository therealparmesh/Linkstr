import Foundation

struct TelegramPost: Sendable {
  let preview: SocialPostPreview
  let video: URL?

  // Coalesce concurrent requests without persisting expiring CDN URLs.
  private static let requests = AsyncRequestCache<String, TelegramPost>()

  static func id(for url: URL) -> String? {
    guard let host = url.host?.lowercased(), ["t.me", "telegram.me", "www.t.me", "www.telegram.me"].contains(host),
      ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.port == nil
    else { return nil }
    let path = url.path(percentEncoded: true)
    guard
      path.range(
        of: #"^/(?:s/)?[A-Za-z][A-Za-z0-9_]{3,31}/[1-9][0-9]{0,9}/?$"#,
        options: .regularExpression) != nil
    else { return nil }
    let parts = path.split(separator: "/").suffix(2)
    guard let name = parts.first?.lowercased(),
      !["joinchat", "share", "proxy", "socks", "login", "addstickers", "boost", "invoice"].contains(name),
      let number = parts.last, Int32(number) != nil
    else { return nil }
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard !query.contains(where: { ["comment", "thread", "story"].contains($0.name.lowercased()) }) else {
      return nil
    }
    return parts.joined(separator: "/")
  }

  static func load(_ url: URL) async -> TelegramPost? {
    guard let id = id(for: url), let endpoint = URL(string: "https://t.me/\(id)?embed=1&mode=tme") else {
      return nil
    }
    return await requests.value(for: id) {
      let agent = SocialVideoExtractionService.mobileUserAgent
      guard let page = await SocialMediaPageLoader.load(endpoint, userAgent: agent),
        page.finalURL.host == "t.me", let html = page.html, !Task.isCancelled
      else { return nil }
      return parse(html, id: id)
    }
  }

  static func invalidate(_ url: URL) async {
    if let id = id(for: url) { await requests.invalidate(id) }
  }

  static func parse(_ html: String, id: String) -> TelegramPost? {
    // The single-post widget must identify exactly the requested message.
    guard html.utf8.count <= 1_048_576 else { return nil }
    let messages = HTMLTagAttributeScanner.attributes(inTagsNamed: "div", html: html).compactMap { $0["data-post"] }
    guard messages.count == 1, messages[0].lowercased() == id.lowercased(),
      !html.contains("tgme_widget_message_error\""), let start = html.range(of: "data-post=")
    else { return nil }
    let html = String(html[start.lowerBound...])

    func text(_ pattern: String) -> String? {
      guard let range = html.range(of: pattern, options: .regularExpression) else { return nil }
      let value = String(html[range])
        .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
        .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
      return LinkMetadataRefreshPolicy.normalizedTitle(HTMLTextDecoder.decodeHTMLEntities(value))
    }

    let videos = HTMLTagAttributeScanner.attributes(inTagsNamed: "video", html: html)
    let sources = Set(
      videos.compactMap { tag -> URL? in
        guard tag["class"]?.split(separator: " ").contains("tgme_widget_message_video") == true,
          let source = tag["src"]
        else { return nil }
        return URL(string: HTMLTextDecoder.decodeHTMLEntities(source))
      })
    let image = HTMLTagAttributeScanner.attributes(inTagsNamed: "i", html: html).first {
      $0["class"]?.contains("tgme_widget_message_video_thumb") == true
    }?["style"]
    let poster = image.flatMap { style -> URL? in
      guard let range = style.range(of: #"https://[^'")\s]+"#, options: .regularExpression) else { return nil }
      return URL(string: HTMLTextDecoder.decodeHTMLEntities(String(style[range])))
    }
    let preview = SocialPostPreview(
      bodyText: text(#"(?s)<div class="tgme_widget_message_text\b.*?</div>"#),
      authorName: text(#"(?s)<a class="tgme_widget_message_owner_name\b.*?</a>"#),
      imageURL: poster
    )
    let isAlbum = html.contains("tgme_widget_message_grouped")
    return TelegramPost(preview: preview, video: !isAlbum && sources.count == 1 ? sources.first : nil)
  }

  static func widget(for id: String) -> String {
    """
    <!doctype html>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>body{margin:0}iframe{display:block;min-width:0!important}</style>
    <body><div id="telegram-container">
    <script>
      const metrics = window.webkit?.messageHandlers?.linkstrEmbedMetrics;
      const timeout = setTimeout(() => metrics?.postMessage({failed:true}), 12000);
      window.addEventListener('message', event => {
        const frame = document.querySelector('iframe');
        if (!frame || event.origin !== 'https://t.me' || event.source !== frame.contentWindow) return;
        let data;
        try { data = JSON.parse(event.data); } catch { return; }
        if (data.event !== 'resize' || !(data.height > 0)) return;
        clearTimeout(timeout);
        document.body.classList.add('linkstr-embed-ready');
        metrics?.postMessage({ready:true, hasRenderedPost:true, height:Number(data.height)});
      });
    </script>
    <script async src="https://telegram.org/js/telegram-widget.js?24"
      data-telegram-post="\(id)" data-width="100%" data-dark="1" data-dark-color="7AA2F7"></script>
    </div></body>
    """
  }
}

extension SocialVideoExtractionService {
  func extractTelegramPost(_ url: URL) async -> ExtractionState {
    guard let post = await TelegramPost.load(url) else {
      return .cannotExtract("couldn’t load this telegram post.")
    }
    guard let video = post.video else { return .noVideo }
    return resolvePlayableMedia(
      from: [video], sourceURL: url, userAgent: Self.mobileUserAgent, cookies: []
    ) ?? .cannotExtract("couldn’t play this telegram video.")
  }
}
