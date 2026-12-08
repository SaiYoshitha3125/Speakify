import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterStreamHandler {
  private let methodChannelName = "com.speakify.app/pdf_intent"
  private let eventChannelName = "com.speakify.app/pdf_intent_events"

  private var eventSink: FlutterEventSink?
  private var pendingInitialPdf: [String: String]?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      let methodChannel = FlutterMethodChannel(
        name: methodChannelName,
        binaryMessenger: controller.binaryMessenger
      )
      methodChannel.setMethodCallHandler { [weak self] call, result in
        if call.method == "getInitialPdfIntent" {
          result(self?.pendingInitialPdf)
          self?.pendingInitialPdf = nil
        } else {
          result(FlutterMethodNotImplemented)
        }
      }

      let eventChannel = FlutterEventChannel(
        name: eventChannelName,
        binaryMessenger: controller.binaryMessenger
      )
      eventChannel.setStreamHandler(self)
    }

    if let url = launchOptions?[.url] as? URL {
      stageIncomingUrl(url, isColdStart: true)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    stageIncomingUrl(url, isColdStart: false)
    return true
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  private func stageIncomingUrl(_ url: URL, isColdStart: Bool) {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed { url.stopAccessingSecurityScopedResource() }
    }

    let fileManager = FileManager.default
    let displayName = url.lastPathComponent.isEmpty ? "document.pdf" : url.lastPathComponent
    let stagingDir = fileManager.temporaryDirectory.appendingPathComponent("incoming_pdfs", isDirectory: true)

    do {
      try fileManager.createDirectory(at: stagingDir, withIntermediateDirectories: true)
      let destUrl = stagingDir.appendingPathComponent("\(UUID().uuidString)_\(displayName)")
      try fileManager.copyItem(at: url, to: destUrl)

      let payload: [String: String] = [
        "path": destUrl.path,
        "displayName": displayName,
      ]
      if isColdStart || eventSink == nil {
        pendingInitialPdf = payload
      } else {
        eventSink?(payload)
      }
    } catch {
      eventSink?(FlutterError(
        code: "PDF_INTENT_ERROR",
        message: error.localizedDescription,
        details: nil
      ))
    }
  }
}
