"""The briefing's .ics reader (E20): folding, all-day, TZID, UTC, weekly BYDAY, INTERVAL, COUNT,
UNTIL, EXDATE, moved and cancelled occurrences, alarms not mistaken for the event."""
import unittest
from datetime import date, datetime
from zoneinfo import ZoneInfo

from echo_core import ics

BERLIN = ZoneInfo("Europe/Berlin")
TODAY = date(2026, 12, 7)  # a Monday

SAMPLE = """BEGIN:VCALENDAR\r
VERSION:2.0\r
BEGIN:VTIMEZONE\r
TZID:Europe/Berlin\r
BEGIN:STANDARD\r
DTSTART:19701025T030000\r
END:STANDARD\r
END:VTIMEZONE\r
BEGIN:VEVENT\r
UID:holiday\r
DTSTART;VALUE=DATE:20261207\r
DTEND;VALUE=DATE:20261208\r
SUMMARY:Office holiday\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:toronto\r
DTSTART;TZID=America/New_York:20261207T030000\r
DTEND;TZID=America/New_York:20261207T040000\r
SUMMARY:Call with Toronto\\, the long\r
  one\r
BEGIN:VALARM\r
ACTION:DISPLAY\r
SUMMARY:Alarm text\r
TRIGGER:-PT10M\r
END:VALARM\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:dentist\r
DTSTART:20261207T150000Z\r
DTEND:20261207T153000Z\r
SUMMARY:Dentist\r
LOCATION:Main St\\, 4\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:standup\r
DTSTART;TZID=Europe/Berlin:20261104T100000\r
DTEND;TZID=Europe/Berlin:20261104T101500\r
RRULE:FREQ=WEEKLY;BYDAY=MO,WE\r
SUMMARY:Team standup\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:tuthu\r
DTSTART;TZID=Europe/Berlin:20261105T110000\r
RRULE:FREQ=WEEKLY;BYDAY=TU,TH\r
SUMMARY:Tuesday and Thursday class\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:fortnight\r
DTSTART;TZID=Europe/Berlin:20261130T140000\r
RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO\r
SUMMARY:Fortnightly review\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:course\r
DTSTART;TZID=Europe/Berlin:20261203T180000\r
RRULE:FREQ=DAILY;COUNT=3\r
SUMMARY:Short course\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:pill\r
DTSTART;TZID=Europe/Berlin:20261201T073000\r
RRULE:FREQ=DAILY;COUNT=10\r
SUMMARY:Daily pill\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:trip\r
DTSTART;TZID=Europe/Berlin:20261201T120000\r
RRULE:FREQ=DAILY;UNTIL=20261206T225959Z\r
SUMMARY:Ended trip\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:walk\r
DTSTART;TZID=Europe/Berlin:20261201T130000\r
RRULE:FREQ=DAILY\r
EXDATE;TZID=Europe/Berlin:20261207T130000\r
SUMMARY:Lunch walk\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:sync\r
DTSTART;TZID=Europe/Berlin:20261201T170000\r
RRULE:FREQ=WEEKLY;BYDAY=MO,TU\r
SUMMARY:Weekly sync\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:sync\r
RECURRENCE-ID;TZID=Europe/Berlin:20261207T170000\r
DTSTART;TZID=Europe/Berlin:20261207T173000\r
SUMMARY:Weekly sync (moved)\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:gone\r
DTSTART;TZID=Europe/Berlin:20261207T200000\r
STATUS:CANCELLED\r
SUMMARY:Cancelled dinner\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:yesterday\r
DTSTART:20261206T100000Z\r
SUMMARY:Yesterday's thing\r
END:VEVENT\r
END:VCALENDAR\r
"""


class IcsTest(unittest.TestCase):
    def events(self, day=TODAY):
        return ics.today_events(SAMPLE, day, BERLIN)

    def summaries(self, day=TODAY):
        return [e.summary for e in self.events(day)]

    def test_today_in_order(self):
        self.assertEqual(self.summaries(), [
            "Office holiday", "Daily pill", "Call with Toronto, the long one", "Team standup",
            "Dentist", "Weekly sync (moved)"])

    def test_all_day(self):
        holiday = self.events()[0]
        self.assertTrue(holiday.all_day)
        self.assertEqual((holiday.start, holiday.end), (TODAY, date(2026, 12, 8)))
        self.assertNotIn("Office holiday", self.summaries(date(2026, 12, 8)))

    def test_tzid_and_utc_in_local_time(self):
        by = {e.summary: e for e in self.events()}
        self.assertEqual(by["Call with Toronto, the long one"].start,
                         datetime(2026, 12, 7, 9, 0, tzinfo=BERLIN))
        self.assertEqual(by["Dentist"].start.strftime("%H:%M"), "16:00")
        self.assertEqual(by["Dentist"].location, "Main St, 4")

    def test_weekly_byday(self):
        self.assertIn("Team standup", self.summaries())  # DTSTART is a Wednesday
        self.assertNotIn("Tuesday and Thursday class", self.summaries())
        self.assertIn("Tuesday and Thursday class", self.summaries(date(2026, 12, 8)))
        self.assertIn("Team standup", self.summaries(date(2026, 12, 9)))

    def test_interval(self):
        self.assertNotIn("Fortnightly review", self.summaries())  # 30 Nov, then 14 Dec
        self.assertIn("Fortnightly review", self.summaries(date(2026, 12, 14)))

    def test_count_and_until(self):
        self.assertNotIn("Short course", self.summaries())       # COUNT=3: 3, 4, 5 Dec
        self.assertIn("Short course", self.summaries(date(2026, 12, 5)))
        self.assertIn("Daily pill", self.summaries())            # COUNT=10: to 10 Dec
        self.assertNotIn("Daily pill", self.summaries(date(2026, 12, 11)))
        self.assertNotIn("Ended trip", self.summaries())         # UNTIL the 6th
        self.assertIn("Ended trip", self.summaries(date(2026, 12, 6)))

    def test_exdate_moved_and_cancelled(self):
        self.assertNotIn("Lunch walk", self.summaries())
        self.assertIn("Lunch walk", self.summaries(date(2026, 12, 8)))
        self.assertNotIn("Weekly sync", self.summaries())
        self.assertNotIn("Cancelled dinner", self.summaries())

    def test_a_broken_event_is_skipped(self):
        text = SAMPLE.replace("DTSTART:20261207T150000Z", "DTSTART:2026-12-07 nonsense")
        self.assertNotIn("Dentist", [e.summary for e in ics.today_events(text, TODAY, BERLIN)])
        self.assertIn("Team standup", [e.summary for e in ics.today_events(text, TODAY, BERLIN)])

    def test_dates_past_9999_or_before_year_1_skip_only_that_event(self):
        bad = ("BEGIN:VEVENT\r\nUID:end\r\nDTSTART;VALUE=DATE:99991231\r\nSUMMARY:End\r\nEND:VEVENT\r\n"
               "BEGIN:VEVENT\r\nUID:wide\r\nDTSTART:20261207T120000Z\r\n"
               "RRULE:FREQ=WEEKLY;INTERVAL=999999999999\r\nSUMMARY:Wide\r\nEND:VEVENT\r\n"
               "BEGIN:VEVENT\r\nUID:old\r\nDTSTART;VALUE=DATE:00010101\r\n"
               "DTEND;VALUE=DATE:99991231\r\nRRULE:FREQ=DAILY\r\nSUMMARY:Old\r\nEND:VEVENT\r\n")
        text = SAMPLE.replace("END:VCALENDAR", bad + "END:VCALENDAR")
        summaries = [e.summary for e in ics.today_events(text, TODAY, BERLIN)]
        self.assertIn("Dentist", summaries)
        self.assertIn("Team standup", summaries)
        self.assertNotIn("Old", summaries)


if __name__ == "__main__":
    unittest.main()
