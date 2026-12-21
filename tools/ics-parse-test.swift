// 시험: mkdir -p /tmp/ipt && cp tools/ics-parse-test.swift /tmp/ipt/main.swift && swiftc ICSParse.swift /tmp/ipt/main.swift -o /tmp/ics-test && /tmp/ics-test
import Foundation
func expect(_ a: Any, _ b: Any, _ n: String) { if "\(a)" != "\(b)" { print("FAIL \(n): \(a) != \(b)"); exit(1) } else { print("ok \(n)") } }
let seoul = TimeZone(identifier: "Asia/Seoul")!
let iso = ISO8601DateFormatter(); iso.timeZone = TimeZone(identifier: "UTC")

// Outlook 첨부: Windows 시간대 이름, 접힌 줄, 이스케이프, VALARM 안의 DESCRIPTION·TRIGGER
let outlook = [
    "BEGIN:VCALENDAR", "METHOD:REQUEST", "PRODID:Microsoft Exchange Server 2010", "BEGIN:VTIMEZONE", "TZID:Korea Standard Time", "END:VTIMEZONE",
    "BEGIN:VEVENT", "UID:040000008200E00074C5B7101A82E008", "SUMMARY;LANGUAGE=ko-KR:분기 회의\\, 2층",
    "DTSTART;TZID=Korea Standard Time:20270115T140000", "DTEND;TZID=Korea Standard Time:20270115T153000",
    "LOCATION;ALTREP=\"https://maps.example.com/a:b\":서울 본사 \\;", " 회의실 A",
    "BEGIN:VALARM", "TRIGGER:-PT15M", "DESCRIPTION:알림", "END:VALARM", "END:VEVENT", "END:VCALENDAR",
].joined(separator: "\r\n")
let o = ICSParse.events(outlook, fallback: "메일 제목", local: seoul)
expect(o.count, 1, "outlook count")
expect(o[0].title, "분기 회의, 2층", "outlook title")
expect(iso.string(from: o[0].start), "2027-01-15T05:00:00Z", "outlook start (KST 14시)")
expect(iso.string(from: o[0].end), "2027-01-15T06:30:00Z", "outlook end")
expect(o[0].location ?? "-", "서울 본사 ;회의실 A", "outlook location (따옴표 안 ':' + 접힌 줄)")
expect(o[0].uid ?? "-", "040000008200E00074C5B7101A82E008", "outlook uid")

// IANA TZID + DURATION, UTC, 종일, 여러 VEVENT, 취소된 VEVENT
let multi = """
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:a1
SUMMARY:뉴욕 출발
DTSTART;TZID=America/New_York:20270301T090000
DURATION:PT2H30M
END:VEVENT
BEGIN:VEVENT
UID:a2
SUMMARY:인천 도착
DTSTART:20270302T060000Z
DTEND:20270302T070000Z
END:VEVENT
BEGIN:VEVENT
UID:a3
SUMMARY:휴가
DTSTART;VALUE=DATE:20270310
DTEND;VALUE=DATE:20270312
END:VEVENT
BEGIN:VEVENT
UID:a4
STATUS:CANCELLED
DTSTART:20270320T010000Z
END:VEVENT
BEGIN:VEVENT
DTSTART:20270321T010000Z
END:VEVENT
END:VCALENDAR
"""
let m = ICSParse.events(multi, fallback: "메일 제목", local: seoul)
expect(m.count, 4, "multi count (취소 1개 빠짐)")
expect(iso.string(from: m[0].start), "2027-03-01T14:00:00Z", "new york start (EST)")
expect(m[0].end.timeIntervalSince(m[0].start), 9000.0, "duration 2h30m")
expect(iso.string(from: m[1].start), "2027-03-02T06:00:00Z", "utc start")
expect(m[2].allDay, true, "all day")
expect(m[2].end.timeIntervalSince(m[2].start), 172800.0, "all day 2일")
expect(m[3].title, "메일 제목", "summary 없으면 메일 제목")
expect(m[3].end.timeIntervalSince(m[3].start), 3600.0, "끝 없으면 1시간")

// METHOD:CANCEL 전체 취소 → 아무것도 안 넣음
expect(ICSParse.events("BEGIN:VCALENDAR\nMETHOD:CANCEL\nBEGIN:VEVENT\nUID:x\nDTSTART:20270101T000000Z\nEND:VEVENT\nEND:VCALENDAR", fallback: "", local: seoul).count, 0, "cancel")
// 모르는 TZID는 기본 시간대로
expect(iso.string(from: ICSParse.date("20270101T090000", tzid: "Nowhere Time", local: seoul)!.0), "2027-01-01T00:00:00Z", "unknown tzid → local")
expect(ICSParse.duration("P1D") ?? 0, 86400.0, "P1D"); expect(ICSParse.duration("P") == nil, true, "empty duration")
print("ALL OK")
