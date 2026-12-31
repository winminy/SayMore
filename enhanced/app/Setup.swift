import AVFoundation
import AppKit
import CryptoKit
import Security

// 터미널 에이전트용 명령(AGENT_SETUP.md). 키는 클립보드에서 키체인으로만 옮기며 읽어서 내보내는 명령은 두지 않는다.
enum Setup {
  static let bundleID = "com.saymore.enhanced"
  static let notification = Notification.Name("com.saymore.enhanced.setup")
  static let panes: [String: Access] = [
    "microphone": .microphone, "input-monitoring": .shortcut, "accessibility": .paste,
  ]

  enum Service: String {
    case elevenlabs, gemini
    var account: String { rawValue + "-api-key" }
    // 다른 서비스의 키나 일반 글을 저장하지 않기 위한 모양 검사다. 길이는 공식 규격이 없어 하한만 둔다.
    func accepts(_ key: String) -> Bool {
      let pattern =
        self == .elevenlabs ? "sk_[A-Za-z0-9]{20,}" : "(AIza|AQ\\.)[A-Za-z0-9._-]{20,}"
      return key.range(of: "^\(pattern)$", options: .regularExpression) != nil
    }
  }

  /// 0 저장, 3 클립보드가 이 서비스의 키가 아님, 4 저장한 키가 이미 있음, 5 키체인 실패
  /// saved는 지금 저장 여부이며 nil이면 확인하지 못한 것이다. 0이 아니면 클립보드를 그대로 둔다.
  static func saveKey(
    _ service: Service, replace: Bool, saved: Bool?, from pasteboard: NSPasteboard, into store: KeyStore
  ) -> Int32 {
    let change = pasteboard.changeCount
    let key = (pasteboard.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard service.accepts(key) else { return 3 }
    if !replace {
      guard let saved else { return 5 }
      if saved { return 4 }
    }
    guard store.save(key) else { return 5 }
    // 그사이 다른 것을 복사했으면 지우지 않는다.
    if pasteboard.changeCount == change { pasteboard.clearContents() }
    return 0
  }

  // 값을 읽지 않고 항목이 있는지만 본다. 키체인 승인 창이 뜨지 않는다.
  static func keySaved(_ service: Service) -> Bool? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: bundleID,
      kSecAttrAccount: service.account, kSecReturnAttributes: true,
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    return status == errSecSuccess ? true : status == errSecItemNotFound ? false : nil
  }

  /// ownPermissions가 false면 권한은 이 프로세스를 띄운 터미널의 것일 수 있어 "unknown"으로 낸다.
  static func status(
    support: URL, bundle: URL, ownPermissions: Bool, running: Bool,
    keySaved: (Service) -> Bool? = keySaved
  ) -> [String: Any] {
    func permission(_ allowed: () -> Bool) -> String {
      ownPermissions ? (allowed() ? "allowed" : "needed") : "unknown"
    }
    var microphone = "unknown"
    if ownPermissions {
      switch PermissionState.microphone(AVCaptureDevice.authorizationStatus(for: .audio)) {
      case .allowed: microphone = "allowed"
      case .needed: microphone = "needed"
      case .denied: microphone = "denied"
      }
    }
    let config = support.appending(path: "preferences.json")
    var prefs: Preferences? = Preferences()
    if FileManager.default.fileExists(atPath: config.path) {
      prefs = (try? Data(contentsOf: config)).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
    }
    let signature = signature(bundle)
    return [
      "app": [
        "path": bundle.path, "signatureValid": signature.valid,
        "certificateSigned": signature.certificate, "running": running,
      ],
      "model": modelReady(support: support, engine: bundle.appending(path: "Contents/Resources/engine"))
        ? "ready" : "missing",
      "keys": [
        "elevenlabs": keySaved(.elevenlabs) as Any? ?? NSNull(),
        "gemini": keySaved(.gemini) as Any? ?? NSNull(),
      ],
      "permissions": [
        "microphone": microphone,
        "accessibility": permission { AXIsProcessTrusted() },
        "inputMonitoring": permission { CGPreflightListenEventAccess() },
      ],
      "engine": prefs.map { $0.useCloud ? "elevenlabs" : "local" } ?? "unknown",
      "polish": prefs.map { $0.polish as Any } ?? NSNull(),
    ]
  }

  private static func signature(_ bundle: URL) -> (valid: Bool, certificate: Bool) {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else {
      return (false, false)
    }
    let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
    var requirement: SecRequirement?
    var text: CFString?
    if SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement {
      SecRequirementCopyString(requirement, [], &text)
    }
    return (
      SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess,
      (text as String?)?.contains("certificate") == true
    )
  }

  // 파일 크기까지만 본다. 해시는 앱이 모델을 준비할 때 확인한다.
  static func modelReady(support: URL, engine: URL) -> Bool {
    guard let requirements = try? Data(contentsOf: engine.appending(path: "requirements.txt")),
      let data = try? Data(contentsOf: engine.appending(path: "models.json")),
      let models = try? JSONSerialization.jsonObject(with: data) as? [String: [Any]], !models.isEmpty
    else { return false }
    let hash = SHA256.hash(data: requirements).map { String(format: "%02x", $0) }.joined()
    guard FileManager.default.fileExists(atPath: support.appending(path: "runtime-\(hash)/.ready").path)
    else { return false }
    return models.allSatisfy { name, expected in
      let size = try? support.appending(path: "models/\(name)").resolvingSymlinksInPath()
        .resourceValues(forKeys: [.fileSizeKey]).fileSize
      return size != nil && size == expected.first as? Int
    }
  }

  // 앱이 꺼져 있을 때만 쓴다. 켜져 있으면 앱이 저장하면서 이 값을 덮는다.
  static func enablePolish(_ config: URL) {
    guard let data = try? Data(contentsOf: config),
      var prefs = try? JSONDecoder().decode(Preferences.self, from: data)
    else { return }
    prefs.polish = true
    try? JSONEncoder().encode(prefs).write(to: config, options: .atomic)
  }

  /// 켜져 있는 앱이 받은 요청. 누구나 보낼 수 있는 알림이라 여기서 하는 일은
  /// 키 다시 읽기와 macOS 권한 요청뿐이다.
  static func apply(_ command: String, to r: Recorder, request: (Access) -> Void = { $0.open() }) {
    let parts = command.split(separator: ":").map(String.init)
    guard parts.count == 2 else { return }
    switch parts[0] {
    case "key": if let service = Service(rawValue: parts[1]) { r.importedKey(service) }
    case "permission": if let access = panes[parts[1]] { request(access) }
    default: break
    }
  }

  // MARK: 명령줄

  static let usage = """
    --status
    --save-key elevenlabs|gemini [--replace]
    --request-permission microphone|input-monitoring|accessibility
    """

  /// 명령이 아니면 nil. 명령이면 처리하고 종료 코드를 돌려준다.
  static func run(_ args: [String]) -> Int32? {
    let support = Library.live.support
    let reply = support.appending(path: "setup-status.json")
    switch args.first {
    case "--status" where args.count == 1:
      // LaunchServices가 띄운 프로세스만 권한을 앱 자신의 것으로 판정받는다.
      if getppid() == 1 {
        return report(status(support: support, bundle: Bundle.main.bundleURL, ownPermissions: true, running: running))
      }
      let id = UUID().uuidString
      let open = Process()
      open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
      open.arguments = ["-n", "-g", Bundle.main.bundlePath, "--args", "--status-write", id]
      if (try? open.run()) != nil {
        open.waitUntilExit()
        let deadline = Date().addingTimeInterval(10)
        while open.terminationStatus == 0, Date() < deadline {
          if let data = try? Data(contentsOf: reply),
            var answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            answer.removeValue(forKey: "id") as? String == id
          {
            return report(answer)
          }
          Thread.sleep(forTimeInterval: 0.1)
        }
      }
      return report(status(support: support, bundle: Bundle.main.bundleURL, ownPermissions: false, running: running))
    case "--status-write" where args.count == 2:
      var answer = status(
        support: support, bundle: Bundle.main.bundleURL, ownPermissions: getppid() == 1, running: running)
      answer["id"] = args[1]
      try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
      guard let data = try? JSONSerialization.data(withJSONObject: answer),
        (try? data.write(to: reply, options: .atomic)) != nil
      else { return 1 }
      return 0
    case "--save-key":
      let replace = args.count == 3 && args[2] == "--replace"
      guard args.count == 2 || replace, let service = Service(rawValue: args[1]) else { break }
      let code = saveKey(
        service, replace: replace, saved: keySaved(service), from: .general,
        into: .keychain(account: service.account))
      if code == 0 {
        if service == .gemini, !running { enablePolish(Library.live.config) }
        post("key:" + service.rawValue)
      }
      print(message(code))
      return code
    case "--request-permission" where args.count == 2 && panes[args[1]] != nil:
      guard running else {
        print("앱이 꺼져 있습니다. 먼저 앱을 여세요. (The app is not running. Open it first.)")
        return 6
      }
      post("permission:" + args[1])
      print("앱에 권한 요청을 보냈습니다. (Asked the app to request the permission.)")
      return 0
    case "--status", "--status-write", "--request-permission", "--help": break
    default: return nil
    }
    print(usage)
    return 2
  }

  static func message(_ code: Int32) -> String {
    switch code {
    case 0: return "키를 저장하고 클립보드를 비웠습니다. (Saved. Clipboard cleared.)"
    case 3: return "클립보드의 내용이 이 서비스의 API 키 모양이 아니라 저장하지 않았습니다. (Not this service's key. Nothing changed.)"
    case 4: return "저장한 키가 이미 있습니다. 바꾸려면 --replace 를 붙이세요. (A key is already saved. Nothing changed.)"
    default: return "키체인에 저장하지 못했습니다. 클립보드는 그대로입니다. (Keychain failed. Nothing changed.)"
    }
  }

  private static var running: Bool {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
      .contains { $0.processIdentifier != getpid() }
  }
  private static func post(_ command: String) {
    DistributedNotificationCenter.default().postNotificationName(
      notification, object: command, userInfo: nil, deliverImmediately: true)
  }
  private static func report(_ status: [String: Any]) -> Int32 {
    guard let data = try? JSONSerialization.data(withJSONObject: status, options: [.prettyPrinted, .sortedKeys])
    else { return 1 }
    print(String(decoding: data, as: UTF8.self))
    return 0
  }
}
