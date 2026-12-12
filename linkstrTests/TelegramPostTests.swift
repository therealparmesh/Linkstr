import XCTest

@testable import linkstr

final class TelegramPostTests: XCTestCase {
  private let id = "public_feed/42"
  private let video = """
    <video class="tgme_widget_message_video js-message_video" src="https://cdn4.telesco.pe/file/token?a=1&amp;b=2">
    </video>
    """

  func testOnlyPublicMessageLinksUseThePlayer() throws {
    for link in ["https://t.me/public_feed/42", "https://telegram.me/s/public_feed/42?single"] {
      let url = try XCTUnwrap(URL(string: link))
      XCTAssertEqual(TelegramPost.id(for: url), id)
      XCTAssertEqual(URLClassifier.mediaStrategy(for: url), .extractionPreferred(embedURL: url))
      XCTAssertEqual(LinkstrPostPreview.source(for: link), "telegram post")
    }
    for link in [
      "https://t.me/public_feed", "https://t.me/c/123/42", "https://t.me/+invite", "https://t.me/login/12345",
      "https://t.me/public_feed/42?comment=12", "https://t.me/public_feed/42/99",
      "https://t.me.example.org/public_feed/42"
    ] {
      XCTAssertEqual(URLClassifier.mediaStrategy(for: link), .link, link)
    }
  }

  func testSingleMessageResolvesDuplicateVideoMarkupAndCaption() throws {
    let html = """
      <div class="tgme_widget_message" data-post="Public_Feed/42">
        <a class="tgme_widget_message_owner_name"><span>Weekend &amp; Co</span></a>
        <i class="tgme_widget_message_video_thumb" style="background-image:url('https://cdn4.telesco.pe/image')"></i>
        \(video)\(video)
        <div class="tgme_widget_message_text js-message_text">don&#39;t<br><b>miss it</b></div>
      </div>
      """
    let post = try XCTUnwrap(TelegramPost.parse(html, id: id))
    XCTAssertEqual(post.video?.absoluteString, "https://cdn4.telesco.pe/file/token?a=1&b=2")
    XCTAssertEqual(post.preview.authorName, "Weekend & Co")
    XCTAssertEqual(post.preview.bodyText, "don't\nmiss it")
    XCTAssertEqual(post.preview.imageURL?.lastPathComponent, "image")
    XCTAssertNil(TelegramPost.parse(html, id: "public_feed/43"))
    XCTAssertNil(TelegramPost.parse(html + #"<div data-post="other/5"></div>"#, id: id))
  }

  func testRejectsUntrustedOrInsecureVideoSources() throws {
    let post = try XCTUnwrap(URL(string: "https://t.me/public_feed/42"))
    let candidates = ["https://cdn4.telesco.pe.example.com/file", "http://cdn4.telesco.pe/file"]
    XCTAssertNil(
      SocialVideoExtractionService.shared.resolvePlayableMedia(
        from: candidates.compactMap(URL.init(string:)), sourceURL: post, userAgent: "test", cookies: []
      ))
  }

  func testNoGuessedVideoForPhotosAlbumsOrRestrictedMessages() throws {
    let start = #"<div data-post="public_feed/42">"#
    let photo = try XCTUnwrap(TelegramPost.parse(start + "<img src='pic.jpg'></div>", id: id))
    XCTAssertNil(photo.video)
    XCTAssertNil(try XCTUnwrap(TelegramPost.parse(video + start + "text</div>", id: id)).video)
    let second = video.replacingOccurrences(of: "/token", with: "/different")
    XCTAssertNil(try XCTUnwrap(TelegramPost.parse(start + video + second + "</div>", id: id)).video)
    let group = start + "<div class='tgme_widget_message_grouped'>" + video + "</div></div>"
    XCTAssertNil(try XCTUnwrap(TelegramPost.parse(group, id: id)).video)
    XCTAssertNil(TelegramPost.parse("<div>private channel</div>", id: id))
  }
}
