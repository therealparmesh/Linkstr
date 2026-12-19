import XCTest

@testable import linkstr

extension SocialVideoExtractionServiceTests {
  func testInstagramPageCombinesSignedCandidatesWithoutFoldingCase() throws {
    let page = try XCTUnwrap(URL(string: "https://m.instagram.com/reel/Requested/next/?site=mobile"))
    let first = "https://cdn.example.org/Clip.mp4?Sig=Ab%2Fc%3D&n=1&n=2+3"
    let second = first.replacingOccurrences(of: "Clip", with: "clip")
    let third = first.replacingOccurrences(of: "Sig=Ab", with: "Sig=ab")
    let html = """
      <script>{"code":"Requested","video_versions":[
        {"url":"\(first)"},{"url":"\(second)"},{"url":"https://device.local/clip.mp4"}
      ]}</script>
      <meta property="og:video" content="\(first)">
      <meta property="og:video:url" content="\(third)">
      <meta property="og:video" content="../Clip.mp4?Sig=Ab%2Fc&amp;n=1">
      <meta property="og:video" content="//user@cdn.example.org/movie.mp4">
      """
    let urls = SocialVideoExtractionService.extractInstagramPageVideoURLs(
      fromHTML: html, expectedPostID: "Requested", relativeTo: page)
    XCTAssertEqual(
      urls.map(\.absoluteString),
      [first, second, third, "https://m.instagram.com/reel/Requested/Clip.mp4?Sig=Ab%2Fc&n=1"])
  }

  func testInstagramFallbackExcludesRecommendationsButKeepsCarouselAndUnlabelledVideo() throws {
    let page = try XCTUnwrap(URL(string: "https://www.instagram.com/reel/Requested/"))
    let child = "https://cdn.example.org/child.mp4"
    let other = "https://cdn.example.org/other.mp4"
    let clip = "https://cdn.example.org/clip.mp4?sig=Ab(123)"
    let html = """
      <script>{"items":[
        {"code":"Requested","carousel_media":[{"code":"Child","video_url":"\(child)"}]},
        {"code":"Related","video_versions":[{"url":"\(other)"},{"url":"\(child)"}]}
      ]}</script>
      <video src="\(clip)"></video>
      """
    let related = SocialVideoExtractionService.relatedInstagramVideos(in: html, pageURL: page)
    let urls = SocialVideoExtractionService.fallbackMediaURLs(in: html, excluding: related)
    XCTAssertEqual(urls.map(\.absoluteString), [child, clip])
  }

  func testInstagramAssetChecksIgnoreSignaturesButRejectPostersAndInitializationSegments() throws {
    let service = SocialVideoExtractionService.shared
    let page = try XCTUnwrap(URL(string: "https://www.instagram.com/p/Requested/"))
    let clip = try XCTUnwrap(URL(string: "https://cdn.example.org/clip.mp4?sig=aInItX%2B"))
    let poster = try XCTUnwrap(URL(string: "https://video.xx.fbcdn.net/poster.mp4"))
    let segment = try XCTUnwrap(URL(string: "https://video.xx.fbcdn.net/init.mp4"))
    let ranked = service.rankCandidates([poster, clip, segment], sourceURL: page)
    let result = service.resolvePlayableMedia(from: ranked, sourceURL: page, userAgent: "test", cookies: [])
    guard case .ready(let candidates) = result else { return XCTFail("Expected the signed clip") }
    XCTAssertEqual(candidates.map(\.playbackURL), [clip])
  }
}
