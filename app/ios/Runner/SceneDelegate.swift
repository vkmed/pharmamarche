import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // «مشاركة» a supplier's PDF from WhatsApp (owner 2026-12-19, as in CAPHA: «عند الضغط علي
  // مشاركة تفتح التطبيق ولا يظهر شي»): the iPhone does not always copy the
  // file into Documents/Inbox any more (tmp/<bundle>-Inbox, or only a link
  // to it). Each PDF the app is opened with is copied there at once, where
  // the app looks (SharedFiles.look); then Flutter gets the call as before.
  // FlutterSceneDelegate has these two (the build of 2026-12-17 said so:
  // «Overriding declaration requires an 'override' keyword»): overridden,
  // its own called after.

  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    SceneDelegate.keep(connectionOptions.urlContexts.map { $0.url })
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    SceneDelegate.keep(URLContexts.map { $0.url })
    super.scene(scene, openURLContexts: URLContexts)
  }

  /// The PDFs copied into Documents/Inbox (the ones already there left).
  static func keep(_ urls: [URL]) {
    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    let inbox = docs.appendingPathComponent("Inbox", isDirectory: true)
    for url in urls where url.isFileURL && url.pathExtension.lowercased() == "pdf" {
      if url.deletingLastPathComponent().standardizedFileURL.path == inbox.standardizedFileURL.path { continue }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      do {
        try fm.createDirectory(at: inbox, withIntermediateDirectories: true)
        let to = inbox.appendingPathComponent(url.lastPathComponent)
        if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
        try fm.copyItem(at: url, to: to)
      } catch {
        NSLog("PharmaMarché shared PDF not kept: \(error)")
      }
    }
  }
}
