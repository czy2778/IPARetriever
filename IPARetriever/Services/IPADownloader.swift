import Foundation
import UIKit

struct DownloadedIPA {
    let fileURL: URL
    let fileName: String
    let size: Int64
}

final class IPADownloader: NSObject, URLSessionDownloadDelegate {
    private var session: URLSession!
    private var progressHandler: ((Double) -> Void)?
    private var completion: ((Result<DownloadedIPA, Error>) -> Void)?
    private var suggestedName: String = "App.ipa"

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.background(withIdentifier: "top.iparetriever.download")
        cfg.isDiscretionary = false
        cfg.sessionSendsLaunchEvents = true
        session = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
    }

    func download(url: URL, fileName: String,
                  progress: @escaping (Double) -> Void,
                  completion: @escaping (Result<DownloadedIPA, Error>) -> Void) {
        self.progressHandler = progress
        self.completion = completion
        self.suggestedName = fileName
        session.downloadTask(with: url).resume()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let p = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
        progressHandler?(p)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        let dir = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Downloads", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(suggestedName)
        try? fm.removeItem(at: dest)
        do {
            try fm.moveItem(at: location, to: dest)
            let size = (try fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
            completion?(.success(DownloadedIPA(fileURL: dest, fileName: suggestedName, size: size)))
        } catch {
            completion?(.failure(error))
        }
        completion = nil
        progressHandler = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            completion?(.failure(error))
            completion = nil
            progressHandler = nil
        }
    }
}

func shareFile(_ url: URL, from controller: UIViewController? = nil) {
    let vc = controller ?? topViewController()
    let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    av.popoverPresentationController?.sourceView = vc?.view
    av.popoverPresentationController?.sourceRect = CGRect(x: UIScreen.main.bounds.midX,
                                                          y: UIScreen.main.bounds.midY, width: 1, height: 1)
    vc?.present(av, animated: true)
}

func topViewController(base: UIViewController? = nil) -> UIViewController? {
    let root = base ?? UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController
    if let nav = root as? UINavigationController { return topViewController(base: nav.visibleViewController) }
    if let tab = root as? UITabBarController { return topViewController(base: tab.selectedViewController) }
    if let presented = root?.presentedViewController { return topViewController(base: presented) }
    return root
}
