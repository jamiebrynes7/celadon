import Foundation
@testable import Phone
import Testing

/// A profile as Xcode puts it into an app, but made up: a property list with bytes of a signature around it.
private func profile(_ content: String) -> Data {
    Data([0x30, 0x82, 0xFF, 0x00]) + Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict><key>Name</key><string>Made up</string>\(content)</dict></plist>
    """.utf8) + Data([0x00, 0xFE, 0x80])
}
private let expires = "<key>ExpirationDate</key><date>2030-12-31T16:41:39Z</date>"
/// They end on 2030-06-01 and 2030-09-01, at 12:00 UTC. Made for this test with openssl.
private let certificate = "MIIBkDCCATWgAwIBAgIUWMiTNVn0pYuaGHSg0K0mORd7O8owCgYIKoZIzj0EAwIwHTEbMBkGA1UEAwwSTWFkZSB1cCBmb3IgYSB0ZXN0MB4XDTMwMDEwMTAwMDAwMFoXDTMwMDYwMTEyMDAwMFowHTEbMBkGA1UEAwwSTWFkZSB1cCBmb3IgYSB0ZXN0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE+kteogsQg8DIyB3EtFIIpVX2P73WQCsNByRTHlZU1qER/MShGg9SJmNvHEuGT85TGkzA1DQHHnpQoJQ2hKnyWKNTMFEwHQYDVR0OBBYEFLzxch1wiLWFZhldbwGJ4e/pcMlKMB8GA1UdIwQYMBaAFLzxch1wiLWFZhldbwGJ4e/pcMlKMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSQAwRgIhAOfBZQ01g4XQ5AOO04nXeI9yXluzmhM+cIM1zKuWXO8tAiEAugtYn7UmANeZjeZ4KsbQTak2Cq8L7FmqoedmptSj+YM="
private let other = "MIIBjzCCATWgAwIBAgIUDvul+yM/Z9wMXCdX4kqfo41IjMcwCgYIKoZIzj0EAwIwHTEbMBkGA1UEAwwSTWFkZSB1cCBmb3IgYSB0ZXN0MB4XDTMwMDEwMTAwMDAwMFoXDTMwMDkwMTEyMDAwMFowHTEbMBkGA1UEAwwSTWFkZSB1cCBmb3IgYSB0ZXN0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAED+rTLw1pGKaN+ixu02EUanpF1UwN5aZK73r8visc1lVnugAZ3FnLg9+m9F2KsG78F5t4LQNgvR0nQHCQ/FcTI6NTMFEwHQYDVR0OBBYEFHD1G81EFaLOvEc6YrGuZmYLRitiMB8GA1UdIwQYMBaAFHD1G81EFaLOvEc6YrGuZmYLRitiMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSAAwRQIgC4Q3PxN0xyTgwshs8+lCDIa8EkMNd/hEJHLJH8a+6ycCIQD9/Sew/n4cvEDqjHRxrgAXe+Wurab/AuiyaJE6sQhMPg=="

private func at(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

/// An app with this profile.
private func bundle(_ profile: Data?) throws -> Bundle {
    let place = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).bundle")
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    try profile?.write(to: place.appending(path: "embedded.mobileprovision"))
    return try #require(Bundle(url: place))
}

struct PushDeviceTests {
    private func entitled(_ environment: String) -> Data { profile(expires + "<key>Entitlements</key><dict><key>aps-environment</key><string>\(environment)</string></dict>") }

    @Test func theEnvironmentIsThatOfTheProfile() throws {
        #expect(PushDevice.Environment.ofThisApp(try bundle(entitled("development"))) == .sandbox)
        #expect(PushDevice.Environment.ofThisApp(try bundle(entitled("production"))) == .production)
        #expect(PushDevice.Environment.ofThisApp(try bundle(nil)) == .production, "an app from the App Store has no profile")
    }

    @Test func theEntitlementLeavesTheDateAlone() {
        #expect(Expiry(profile: entitled("development")) == .on(at("2030-12-31T16:41:39Z")))
    }

    @Test func theTokenIsInHex() {
        #expect(PushDevice(token: Data([0x00, 0x0A, 0xFF]), environment: .sandbox).token == "000aff")
    }
}

struct ExpiryTests {
    @Test func theDateIsInTheProfile() {
        #expect(Expiry(profile: profile(expires)) == .on(at("2030-12-31T16:41:39Z")))
    }

    @Test func aCertificateThatEndsEarlierCounts() {
        let both = { (end: String) in "<key>ExpirationDate</key><date>\(end)</date><key>DeveloperCertificates</key><array><data>\(certificate)</data></array>" }
        #expect(Expiry(profile: profile(both("2030-12-31T16:41:39Z"))) == .on(at("2030-06-01T12:00:00Z")))
        #expect(Expiry(profile: profile(both("2030-03-01T00:00:00Z"))) == .on(at("2030-03-01T00:00:00Z")))
    }

    @Test func aCertificateThatCannotBeReadIsPassedOver() {
        #expect(Expiry(profile: profile(expires + "<key>DeveloperCertificates</key><array><data>AAAA</data></array>")) == .on(at("2030-12-31T16:41:39Z")))
    }

    @Test(arguments: [
        Data(), Data("not a profile".utf8), profile(""), profile("<key>ExpirationDate</key><string>soon</string>"), profile("<key>"),
        Data("</plist><?xml".utf8), profile(expires).prefix(200),
    ]) func aBrokenProfileIsNoDate(data: Data) {
        #expect(Expiry(profile: data) == .unknown)
    }

    @Test func onlyTheCertificateThatSignedTheAppCounts() throws {
        let both = profile(expires + "<key>DeveloperCertificates</key><array><data>\(certificate)</data><data>\(other)</data></array>")
        let signature = try #require(Data(base64Encoded: other))
        #expect(Expiry(profile: both, executable: Data("code".utf8) + signature + Data([0, 0])) == .on(at("2030-09-01T12:00:00Z")))
        #expect(Expiry(profile: both, executable: Data("code".utf8)) == .on(at("2030-06-01T12:00:00Z")), "the safe side, if none is found")
    }

    @Test func aBuildWithoutAProfileNeverExpires() throws {
        #expect(Expiry.ofThisApp(try bundle(nil)) == .never)
        #expect(Expiry.ofThisApp(try bundle(profile(expires))) == .on(at("2030-12-31T16:41:39Z")))
        #expect(Expiry.ofThisApp(try bundle(Data("broken".utf8))) == .unknown)
    }
}

private let london: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    return calendar
}()

struct ReminderPlanTests {
    private let end = at("2030-12-31T16:41:39Z")
    private func next(_ now: String, isOn: Bool = true, last: ReminderPlan? = nil, end: Date? = nil) -> ReminderPlan? {
        ReminderPlan.next(end: end ?? self.end, now: at(now), isOn: isOn, last: last, calendar: london)
    }

    @Test func itComesInTheMorningTwoWeeksBefore() {
        #expect(next("2030-01-01T12:00:00Z")?.date == at("2030-12-17T10:00:00Z"))
        #expect(next("2030-12-17T09:59:00Z")?.date == at("2030-12-17T10:00:00Z"))
        // By the clock of the place, which is an hour ahead in the summer.
        #expect(next("2030-01-01T12:00:00Z", end: at("2030-07-20T23:30:00Z"))?.date == at("2030-07-07T09:00:00Z"))
    }

    @Test func itDoesNotComeWhileTheSwitchIsOff() {
        #expect(next("2030-01-01T12:00:00Z", isOn: false) == nil)
        #expect(next("2030-12-20T12:00:00Z", isOn: false, last: ReminderPlan(end: end, date: at("2030-12-21T10:00:00Z"))) == nil)
    }

    @Test func withLessTimeItComesTheNextDay() {
        #expect(next("2030-12-17T10:01:00Z")?.date == at("2030-12-18T10:00:00Z"))
        #expect(next("2030-12-25T00:30:00Z")?.date == at("2030-12-26T10:00:00Z"))
        #expect(next("2030-12-31T09:00:00Z") == nil, "the next morning is too late")
        #expect(next("2031-01-05T09:00:00Z") == nil)
    }

    @Test(arguments: ["T08:00:00Z", "T10:00:00Z", "T23:00:00Z"]) func startsEveryDayBringItOnce(time: String) {
        var last: ReminderPlan?, dates: Set<Date> = []
        for day in 18 ... 31 {
            last = next("2030-12-\(day)\(time)", last: last)
            if let last { dates.insert(last.date) }
        }
        #expect(dates == [at("2030-12-19T10:00:00Z")])
    }

    @Test func afterTheUsualOneNoOtherComes() {
        let usual = next("2030-11-01T12:00:00Z")
        for day in 17 ... 31 { #expect(next("2030-12-\(day)T12:00:00Z", last: usual) == usual) }
    }

    @Test func installingAgainMovesIt() {
        let old = next("2030-12-20T12:00:00Z"), later = at("2031-12-20T12:00:00Z")
        #expect(next("2030-12-20T13:00:00Z", last: old, end: later)?.date == at("2031-12-06T10:00:00Z"))
    }
}

/// iOS, as far as the reminder knows it.
@MainActor private final class FakePhone: Notifier {
    var allowed: Bool?, answer = true, fails = false
    private(set) var asked = 0
    /// The player doesn't answer yet.
    var holdsAnswer = false
    /// What is to come, of which iOS keeps one per ID.
    private(set) var planned: (message: Reminder.Message, date: Date)?

    func isAllowed() async -> Bool? {
        await Task.yield()
        return allowed
    }
    func ask() async -> Bool {
        asked += 1
        repeat { await Task.yield() } while holdsAnswer
        allowed = answer
        return answer
    }
    func plan(_ message: Reminder.Message, at date: Date) async throws {
        await Task.yield()
        if fails { throw CancellationError() }
        planned = (message, date)
    }
    func cancel() { planned = nil }
}

@MainActor struct ReminderTests {
    private let phone = FakePhone(), defaults: UserDefaults, end = at("2030-12-31T16:41:39Z")

    init() throws { defaults = try #require(UserDefaults(suiteName: "test-\(UUID())")) }

    /// As after a start of the app.
    private func start(_ now: String = "2030-01-01T12:00:00Z", _ expiry: Expiry? = nil) async -> Reminder {
        let reminder = Reminder(expiry: expiry ?? .on(end), settings: PhoneSettings(defaults), notifier: phone, now: { at(now) }, calendar: { london })
        await reminder.refresh()
        return reminder
    }

    @Test func iOSAsksOnlyOnceThePlayerWantsIt() async {
        let reminder = await start()
        #expect(reminder.state == .off && phone.asked == 0 && phone.planned == nil)
        await reminder.turn(true)
        #expect(reminder.isOn && phone.asked == 1 && phone.planned?.date == at("2030-12-17T10:00:00Z"))
        #expect(reminder.words == "Comes on 17 December 2030" && reminder.lastDay == "31 December 2030")
        #expect(phone.planned?.message == .init(title: "Celadon stops opening on 31 December 2030", body: "Install it again before then. Your collection is safe on the server."))
        #expect(await start().isOn)
        #expect(phone.asked == 1)
        await reminder.turn(false)
        #expect(!reminder.isOn && phone.planned == nil)
        #expect(await !start().isOn)
    }

    @Test func afterANoTheSwitchStaysOff() async {
        phone.answer = false
        let reminder = await start()
        await reminder.turn(true)
        #expect(!reminder.isOn && reminder.state == .declined && phone.planned == nil)
        await reminder.turn(true)
        #expect(!reminder.isOn && phone.asked == 1)
        phone.allowed = true
        await reminder.refresh()
        #expect(reminder.state == .off)
    }

    @Test func itIsBackOnceThePhoneLetsItComeAgain() async {
        let reminder = await start()
        await reminder.turn(true)
        phone.allowed = false
        await reminder.refresh()
        #expect(reminder.state == .declined)
        phone.allowed = true
        await reminder.refresh()
        #expect(reminder.isOn && phone.planned != nil)
    }

    @Test func everyStartPlansItForTheBuildThatRuns() async {
        await start().turn(true)
        _ = await start("2030-10-01T12:00:00Z", .on(at("2031-10-01T12:00:00Z")))
        #expect(phone.planned?.date == at("2031-09-17T09:00:00Z"))
        _ = await start("2030-10-01T12:00:00Z", .never)
        #expect(phone.planned == nil)
    }

    @Test func theSwitchBringsItAgainOnTheLastDays() async {
        await start().turn(true)
        let late = await start("2030-12-20T12:00:00Z")
        #expect(late.isOn && late.state == .over && late.isNear)
        await late.turn(false)
        await late.turn(true)
        #expect(phone.planned?.date == at("2030-12-21T10:00:00Z"))
    }

    @Test func aReminderThatThePhoneRefusesIsTriedAgain() async {
        phone.fails = true
        let reminder = await start()
        await reminder.turn(true)
        #expect(reminder.isOn && reminder.state == .failed)
        phone.fails = false
        #expect(await start().words == "Comes on 17 December 2030")
        #expect(phone.planned != nil)
    }

    @Test func aRefusalLeavesTheOneThatIsPlanned() async {
        await start().turn(true)
        phone.fails = true
        #expect(await start().words == "Comes on 17 December 2030")
        #expect(phone.planned?.date == at("2030-12-17T10:00:00Z"))
        let moved = await start("2030-01-01T12:00:00Z", .on(at("2031-10-01T12:00:00Z")))
        #expect(moved.state == .failed && phone.planned == nil, "the date of the build before is wrong now")
    }

    @Test func theLastTurnOfTheSwitchCounts() async {
        let reminder = await start()
        phone.holdsAnswer = true
        let on = Task { await reminder.turn(true) }
        while phone.asked == 0 { await Task.yield() }
        let off = Task { await reminder.turn(false) }
        // Long enough for it to overtake the first, if nothing held it back.
        for _ in 0 ..< 50 { await Task.yield() }
        phone.holdsAnswer = false
        await on.value
        await off.value
        #expect(reminder.state == .off && phone.planned == nil)
        #expect(await start().state == .off)
    }

    @Test func aReminderThatCameWhileTheAppWasOpenIsNotToCome() async {
        var time = at("2030-12-17T09:00:00Z")
        let reminder = Reminder(expiry: .on(end), settings: PhoneSettings(defaults), notifier: phone, now: { time }, calendar: { london })
        await reminder.turn(true)
        #expect(reminder.words == "Comes on 17 December 2030")
        time = at("2030-12-17T10:00:00Z")
        #expect(reminder.isOn && reminder.state == .over && reminder.words == "Nothing more to come for this build")
    }

    @Test func theDateStandsOutFromTheReminderOn() async {
        #expect(await !start("2030-12-17T09:59:00Z").isNear)
        #expect(await start("2030-12-17T10:00:00Z").isNear)
        #expect(await !start("2030-12-17T10:00:00Z", .never).isNear)
    }
}

@MainActor struct PhoneSettingsTests {
    @Test func theTiltIsOnUntilThePlayerSwitchesItOff() throws {
        let defaults = try #require(UserDefaults(suiteName: "test-\(UUID())")), settings = PhoneSettings(defaults)
        #expect(settings.isTilting)
        settings.isTilting = false
        #expect(!PhoneSettings(defaults).isTilting)
        settings.isTilting = true
        #expect(PhoneSettings(defaults).isTilting)
    }
}
