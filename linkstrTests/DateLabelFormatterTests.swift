import XCTest

@testable import linkstr

final class DateLabelFormatterTests: XCTestCase {
  func testYesterdayUsesReferenceDayAcrossDaylightSavingChange() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
    let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2023, month: 3, day: 12, hour: 1)))
    let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2023, month: 3, day: 13, minute: 5)))
    XCTAssertEqual(DateLabelFormatter.listTimestamp(for: day, now: now, calendar: calendar), "yesterday")
    XCTAssertTrue(DateLabelFormatter.messageTimestamp(for: day, now: now, calendar: calendar).hasPrefix("yesterday, "))
  }
}
