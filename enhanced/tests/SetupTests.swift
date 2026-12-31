// 터미널 에이전트용 명령(Setup)을 시험한다. 지어낸 키, 이름을 따로 붙인 클립보드, 가짜 키 저장소만 쓴다.
// 실행: scripts/test.sh setup
import AppKit
import CryptoKit
import Foundation

private let eleven = "sk_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
private let gemini = "AIza" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
private let geminiAQ = "AQ." + UUID().uuidString

private final class Store: @unchecked Sendable {
  private let lock = NSLock()
  private var saved: String?
  var refusing = false
  var value: String? {
    get { lock.withLock { saved } }
    set { lock.withLock { saved = newValue } }
  }
  var store: KeyStore {
    KeyStore(
      read: { self.value.map { .key($0) } ?? .missing },
      save: { key in
        guard !self.refusing else { return false }
        self.value = key
        return true
      },
      delete: { self.value = nil; return true })
  }
}

@MainActor func runSetupTests(root: URL, keyFile: String) -> Int32 {
  try? [eleven, gemini, geminiAQ].joined(separator: "\n").appending("\n")
    .write(toFile: keyFile, atomically: true, encoding: .utf8)
  var failures = 0
  var problems = [String]()
  func check(_ good: Bool, _ message: String) { if !good { problems.append(message) } }
  func test(_ name: String, _ body: () throws -> Void) {
    problems = []
    do { try body() } catch { problems.append("\(error)") }
    if problems.isEmpty { return print("통과 \(name)") }
    failures += 1
    print("실패 \(name)")
    problems.forEach { print("  - \($0)") }
  }
  func wait(_ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(5)
    while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    return done()
  }
  let board = NSPasteboard(name: .init("saymore-setup-test-\(UUID().uuidString)"))
  defer { board.releaseGlobally() }
  func copy(_ text: String) {
    board.clearContents()
    board.setString(text, forType: .string)
  }
  var left: String? { board.string(forType: .string) }

  test("맞는 키는 저장하고 클립보드를 비움") {
    for (service, key) in [(Setup.Service.elevenlabs, eleven), (.gemini, gemini), (.gemini, geminiAQ)] {
      let store = Store()
      copy("  \(key)\n")
      let code = Setup.saveKey(service, replace: false, saved: false, from: board, into: store.store)
      check(code == 0 && store.value == key, "\(service) 종료 코드 \(code)")
      check(left == nil, "\(service) 클립보드가 남음")
    }
  }
  test("다른 키나 일반 글은 저장하지도 지우지도 않음") {
    let cases: [(Setup.Service, String)] = [
      (.elevenlabs, gemini), (.elevenlabs, geminiAQ), (.gemini, eleven), (.elevenlabs, "회의 메모"),
      (.gemini, ""), (.elevenlabs, "sk_short"), (.elevenlabs, eleven + " 뒤에 붙은 말"), (.gemini, gemini + "\n둘째 줄"),
    ]
    for (service, text) in cases {
      let store = Store()
      copy(text)
      let code = Setup.saveKey(service, replace: true, saved: false, from: board, into: store.store)
      check(code == 3 && store.value == nil, "\(service) 종료 코드 \(code)")
      check(left == text, "\(service) 클립보드가 바뀜")
    }
  }
  test("이미 있는 키는 --replace 없이 바꾸지 않고, 실패하면 클립보드를 남김") {
    let store = Store()
    store.value = "old"
    copy(eleven)
    func save(_ replace: Bool, _ saved: Bool?) -> Int32 {
      Setup.saveKey(.elevenlabs, replace: replace, saved: saved, from: board, into: store.store)
    }
    check(save(false, true) == 4 && store.value == "old" && left == eleven, "있는 키를 바꿈")
    check(save(false, nil) == 5 && store.value == "old" && left == eleven, "확인하지 못했는데 저장")
    store.refusing = true
    check(save(true, true) == 5 && store.value == "old" && left == eleven, "저장 실패 처리")
    store.refusing = false
    check(save(true, true) == 0 && store.value == eleven && left == nil, "교체하지 않음")
    for code: Int32 in [0, 3, 4, 5] { print(Setup.message(code)) }
  }
  test("상태는 값 없이 내고, 앱 자신의 권한이 아니면 unknown") {
    let support = root.appending(path: "status")
    let bundle = root.appending(path: "Fake.app")
    let engine = bundle.appending(path: "Contents/Resources/engine")
    try FileManager.default.createDirectory(at: engine, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    func status(_ own: Bool) -> [String: Any] {
      Setup.status(support: support, bundle: bundle, ownPermissions: own, running: false) {
        $0 == .elevenlabs ? true : nil
      }
    }
    var answer = status(false)
    let permissions = answer["permissions"] as? [String: String]
    check(permissions == ["microphone": "unknown", "accessibility": "unknown", "inputMonitoring": "unknown"], "권한 \(String(describing: permissions))")
    let keys = answer["keys"] as? [String: Any]
    check(keys?["elevenlabs"] as? Bool == true && keys?["gemini"] is NSNull, "키 \(String(describing: keys))")
    check(answer["engine"] as? String == "elevenlabs" && answer["polish"] as? Bool == false, "기본 설정")
    check(answer["model"] as? String == "missing", "빈 폴더인데 모델 있음")
    check((answer["app"] as? [String: Any])?["signatureValid"] as? Bool == false, "서명 없는 묶음")
    let own = status(true)["permissions"] as? [String: String]
    check(own?.values.allSatisfy { ["allowed", "needed", "denied"].contains($0) } == true, "앱 권한 \(String(describing: own))")

    var prefs = Preferences()
    prefs.useCloud = false
    prefs.polish = true
    try JSONEncoder().encode(prefs).write(to: support.appending(path: "preferences.json"))
    let requirements = Data("pkg\n".utf8)
    try requirements.write(to: engine.appending(path: "requirements.txt"))
    try Data(#"{"m/weights": [3, "hash"]}"#.utf8).write(to: engine.appending(path: "models.json"))
    let hash = SHA256.hash(data: requirements).map { String(format: "%02x", $0) }.joined()
    let env = support.appending(path: "runtime-\(hash)")
    try FileManager.default.createDirectory(at: env, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: support.appending(path: "models/m"), withIntermediateDirectories: true)
    try Data("ab".utf8).write(to: support.appending(path: "models/m/weights"))
    try Data().write(to: env.appending(path: ".ready"))
    check(status(false)["model"] as? String == "missing", "크기가 다른 모델")
    try Data("abc".utf8).write(to: support.appending(path: "models/m/weights"))
    answer = status(false)
    check(answer["model"] as? String == "ready", "준비된 모델")
    check(answer["engine"] as? String == "local" && answer["polish"] as? Bool == true, "저장한 설정")
    try Data("{".utf8).write(to: support.appending(path: "preferences.json"))
    check(status(false)["engine"] as? String == "unknown", "읽지 못한 설정")
    Setup.enablePolish(support.appending(path: "preferences.json"))
    check(try Data(contentsOf: support.appending(path: "preferences.json")) == Data("{".utf8), "손상된 설정을 덮음")
    let data = try JSONSerialization.data(withJSONObject: answer, options: .sortedKeys)
    print(String(decoding: data, as: UTF8.self))
  }
  test("켜진 앱은 알림을 받으면 키를 다시 읽고, 키가 바뀔 때만 정돈을 켬") {
    let support = root.appending(path: "apply")
    let cloud = Store(), polish = Store()
    let library = Library(support: support, docs: support)
    try library.prepare()
    let r = Recorder(library, simulation: true)
    r.keyStore = cloud.store
    r.polishKeyStore = polish.store
    @MainActor func apply(_ command: String) {
      var asked = false
      Setup.apply(command, to: r) { _ in asked = true }
      check(!asked, "\(command)가 권한을 요청")
    }
    cloud.value = eleven
    apply("key:elevenlabs")
    check(wait { r.hasCloudKey }, "ElevenLabs 키를 읽지 않음")
    check(!r.prefs.polish, "정돈이 켜짐")
    polish.value = gemini
    apply("key:gemini")
    check(wait { r.prefs.polish }, "정돈을 켜지 않음")
    r.prefs.polish = false
    apply("key:gemini")
    _ = wait { false }
    check(!r.prefs.polish, "같은 키의 알림이 정돈을 켬")
    for bad in ["key", "key:other", "read:gemini", "permission:camera", ""] { apply(bad) }
    var asked = [Access]()
    for pane in ["microphone", "input-monitoring", "accessibility"] {
      Setup.apply("permission:" + pane, to: r) { asked.append($0) }
    }
    check(asked == [.microphone, .shortcut, .paste], "권한 요청 \(asked)")
  }
  test("앱의 다른 실행 인자는 명령으로 보지 않고, 키를 읽는 명령은 없음") {
    for args in [[], ["--setup"], ["--background"], ["--smoke"], ["--check-audio", "x"]] {
      check(Setup.run(args) == nil, "\(args)를 명령으로 처리")
    }
    for args in [["--save-key"], ["--save-key", "openai"], ["--save-key", "gemini", eleven], ["--status", "extra"], ["--request-permission", "camera"], ["--help"]] {
      check(Setup.run(args) == 2, "\(args.first!) 잘못된 인자를 받음")
    }
    check(!["get", "read", "show", "export"].contains { Setup.usage.contains($0) }, "읽기 명령")
  }
  return failures == 0 ? 0 : 1
}
