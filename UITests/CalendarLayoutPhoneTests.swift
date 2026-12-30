// covers: Sources/Calendar/{CalendarView,CalendarLeft,CalendarGrids,CalendarStore,PlaceTasks,OpenTime}.swift, NC/{CalendarDays,OpenDay}.swift
import XCTest

/// The same on the iPhone, where the month, the calendars and Place tasks are sheets. Screenshots "phone-layout-…".
final class CalendarLayoutPhoneTests: CalendarLayoutTests {
    override class var forPhone: Bool { true }
}
