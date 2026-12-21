// 캘린더 초대 파일(.ics, RFC 5545) 읽기 — 메일 → 일정 규칙 2번이 쓴다. Foundation만 써서 따로 시험할 수 있다(tools/ics-parse-test.swift).
//  - 접힌 줄 펴기, 여러 VEVENT, DTSTART/DTEND/DURATION, TZID(IANA 이름 + 흔한 Windows 이름), UTC(Z), 종일(VALUE=DATE)
//  - METHOD:CANCEL이거나 STATUS:CANCELLED인 일정은 빼고, SUMMARY·LOCATION의 \n \, \; \\ 이스케이프를 푼다
import Foundation

struct ICSEvent {
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var location: String?
    var uid: String?
}

enum ICSParse {
    /// Outlook·Exchange가 TZID에 쓰는 Windows 시간대 이름 중 흔한 것
    static let windowsZones: [String: String] = [
        "korea standard time": "Asia/Seoul", "tokyo standard time": "Asia/Tokyo", "china standard time": "Asia/Shanghai",
        "singapore standard time": "Asia/Singapore", "taipei standard time": "Asia/Taipei",
        "pacific standard time": "America/Los_Angeles", "mountain standard time": "America/Denver",
        "central standard time": "America/Chicago", "eastern standard time": "America/New_York",
        "gmt standard time": "Europe/London", "w. europe standard time": "Europe/Berlin", "romance standard time": "Europe/Paris",
        "central europe standard time": "Europe/Budapest", "aus eastern standard time": "Australia/Sydney",
        "utc": "UTC", "coordinated universal time": "UTC",
    ]

    static func zone(_ tzid: String?, local: TimeZone) -> TimeZone {
        guard var id = tzid?.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")), !id.isEmpty else { return local }
        if id.hasPrefix("/") { id.removeFirst() }   // "/Asia/Seoul" 꼴(옛 Lotus·일부 생성기)
        if let z = TimeZone(identifier: id) { return z }
        if let w = windowsZones[id.lowercased()], let z = TimeZone(identifier: w) { return z }
        return local
    }

    /// 20261003 / 20261003T150000 / 20261003T060000Z → (시각, 종일 여부)
    static func date(_ value: String, tzid: String?, local: TimeZone) -> (Date, Bool)? {
        let s = value.trimmingCharacters(in: .whitespaces)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
        if s.count == 8 { f.dateFormat = "yyyyMMdd"; f.timeZone = local; return f.date(from: s).map { ($0, true) } }
        if s.hasSuffix("Z") { f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"; f.timeZone = TimeZone(identifier: "UTC"); return f.date(from: s).map { ($0, false) } }
        f.dateFormat = "yyyyMMdd'T'HHmmss"; f.timeZone = zone(tzid, local: local); return f.date(from: s).map { ($0, false) }
    }

    /// DURATION: P1D / PT1H30M / P1W / PT45M
    static func duration(_ v: String) -> TimeInterval? {
        guard let re = try? NSRegularExpression(pattern: "^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$") else { return nil }
        let s = v.trimmingCharacters(in: .whitespaces)
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func g(_ i: Int) -> Double { Range(m.range(at: i), in: s).flatMap { Double(s[$0]) } ?? 0 }
        let t = g(2) * 604800 + g(3) * 86400 + g(4) * 3600 + g(5) * 60 + g(6)
        return t > 0 ? t : nil
    }

    static func unescape(_ s: String) -> String {
        var out = "", esc = false
        for ch in s {
            if esc { out.append(ch == "n" || ch == "N" ? "\n" : ch); esc = false }
            else if ch == "\\" { esc = true }
            else { out.append(ch) }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 한 줄 "NAME;P1=a;P2=\"b:c\":VALUE" → (NAME, [P1: a, P2: b:c], VALUE). 따옴표 안의 ':' ';'는 나누지 않는다
    static func line(_ l: String) -> (String, [String: String], String)? {
        var inQ = false, cut: String.Index? = nil
        for i in l.indices {
            if l[i] == "\"" { inQ.toggle() } else if l[i] == ":" && !inQ { cut = i; break }
        }
        guard let c = cut else { return nil }
        let head = String(l[..<c]), value = String(l[l.index(after: c)...])
        var parts: [String] = [], cur = ""; inQ = false
        for ch in head { if ch == "\"" { inQ.toggle(); cur.append(ch) } else if ch == ";" && !inQ { parts.append(cur); cur = "" } else { cur.append(ch) } }
        parts.append(cur)
        var params: [String: String] = [:]
        for p in parts.dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return (parts[0].uppercased(), params, value)
    }

    static func events(_ ics: String, fallback: String, local: TimeZone = .current) -> [ICSEvent] {
        let t = ics.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                   .replacingOccurrences(of: "\n[ \t]", with: "", options: .regularExpression)
        let lines = t.components(separatedBy: "\n")
        var out: [ICSEvent] = []
        var cur: [(String, [String: String], String)]? = nil
        var depth = 0   // VEVENT 안의 VALARM 같은 하위 블록은 건너뛴다
        for raw in lines {
            guard let l = line(raw) else { continue }
            let (name, _, value) = l
            let v = value.trimmingCharacters(in: .whitespaces).uppercased()
            if name == "METHOD" && v == "CANCEL" { return [] }
            if name == "BEGIN" {
                if v == "VEVENT" && cur == nil { cur = []; depth = 0 } else if cur != nil { depth += 1 }
                continue
            }
            if name == "END" {
                if v == "VEVENT", depth == 0, let props = cur { if let e = event(props, fallback: fallback, local: local) { out.append(e) }; cur = nil }
                else if cur != nil { depth -= 1 }
                continue
            }
            if cur != nil && depth == 0 { cur!.append(l) }
        }
        return out
    }

    private static func event(_ props: [(String, [String: String], String)], fallback: String, local: TimeZone) -> ICSEvent? {
        func p(_ n: String) -> (params: [String: String], value: String)? { props.first { $0.0 == n }.map { ($0.1, $0.2) } }
        if p("STATUS")?.value.trimmingCharacters(in: .whitespaces).uppercased() == "CANCELLED" { return nil }
        guard let ds = p("DTSTART"), let (st, allDay) = date(ds.value, tzid: ds.params["TZID"], local: local) else { return nil }
        var en: Date
        if let de = p("DTEND"), let (d, _) = date(de.value, tzid: de.params["TZID"], local: local), d > st { en = d }
        else if let du = p("DURATION").flatMap({ duration($0.value) }) { en = st.addingTimeInterval(du) }
        else { en = st.addingTimeInterval(allDay ? 86400 : 3600) }
        if en <= st { en = st.addingTimeInterval(allDay ? 86400 : 3600) }
        let title = p("SUMMARY").map { unescape($0.value) }.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        let loc = p("LOCATION").map { unescape($0.value) }.flatMap { $0.isEmpty ? nil : $0 }
        let uid = p("UID").map { $0.value.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        return ICSEvent(title: title, start: st, end: en, allDay: allDay, location: loc, uid: uid)
    }
}
