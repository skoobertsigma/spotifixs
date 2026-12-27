import Foundation
import MusicKit

// Apple handles signing for the installed app ID. Only public catalogue
// metadata is requested. Neither user tokens nor library data leave MusicKit.
@objc(SGArtistMusicKit)
final class SGArtistMusicKit: NSObject {
    private static var hasPurpose: Bool {
        guard let purpose = Bundle.main.object(forInfoDictionaryKey: "NSAppleMusicUsageDescription") as? String
        else { return false }
        return !purpose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // A re-signed build may have media permission but no MusicKit service.
    // Avoid a failed signing attempt on every artist until a retry or reconnect.
    private static let lock = NSLock()
    private static var retryAt: TimeInterval = 0
    private static func cooldown(_ seconds: TimeInterval) {
        lock.lock()
        retryAt = ProcessInfo.processInfo.systemUptime + seconds
        lock.unlock()
    }
    @objc static func authorized() -> Bool {
        guard hasPurpose && MusicAuthorization.currentStatus == .authorized else { return false }
        lock.lock()
        defer { lock.unlock() }
        return ProcessInfo.processInfo.systemUptime >= retryAt
    }

    // Only an explicit action in Artist Artwork may show the system prompt.
    // A permission grant alone does not establish that this app ID can sign.
    @objc(connect:)
    static func connect(_ done: @escaping (Int) -> Void) {
        Task { @MainActor in
            guard hasPurpose else { done(-1); return }
            let status = await MusicAuthorization.request()
            guard status == .authorized else { done(-2); return }
            guard let url = URL(string: "https://api.music.apple.com/v1/storefronts/us") else { done(-1); return }
            cooldown(0)
            send(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)) { _, _, code in
                DispatchQueue.main.async { done(code) }
            }
        }
    }

    @objc(send:reply:)
    static func send(_ request: URLRequest, reply: @escaping (Data?, HTTPURLResponse?, Int) -> Void) {
        guard authorized(), let url = request.url, url.scheme == "https",
              url.host == "api.music.apple.com", url.user == nil, url.password == nil,
              url.port == nil, url.fragment == nil, request.httpMethod == "GET",
              request.value(forHTTPHeaderField: "Authorization") == nil,
              url.path == "/v1/storefronts/us" || url.path.hasPrefix("/v1/catalog/us/artists/") else {
            reply(nil, nil, -1)
            return
        }
        Task {
            do {
                let result = try await MusicDataRequest(urlRequest: request).response()
                reply(result.data, result.urlResponse, result.urlResponse.statusCode)
            } catch let error as MusicDataRequest.Error {
                if error.status == 401 || error.status == 403 { cooldown(900) }
                reply(nil, error.originalResponse.urlResponse, error.status)
            } catch MusicTokenRequestError.developerTokenRequestFailed {
                cooldown(900)
                reply(nil, nil, -1)
            } catch MusicTokenRequestError.permissionDenied {
                reply(nil, nil, -2)
            } catch {
                reply(nil, nil, 0)
            }
        }
    }
}
