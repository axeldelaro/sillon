import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network
import UIKit

/// Built-in local Wi-Fi Collaborative Jam HTTP Server (NWListener) + native CoreImage QR Code generator.
/// Works alongside BLE Nearby Jam so friends without the app can simply scan the QR code on Wi-Fi!
@MainActor
public final class WifiJamServer: ObservableObject {
    @Published public var isRunning: Bool = false
    @Published public var joinUrl: String = ""
    @Published public var qrImage: UIImage? = nil

    public var buildStateDict: (() -> [String: Any])?
    public var onRpcCommand: (([String: Any]) -> [String: Any])?

    private var listener: NWListener?
    private var token: String = ""

    public func start(shortCode: String) {
        stop()
        token = shortCode.replacingOccurrences(of: "-", with: "").lowercased()
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: .any)
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in
                    guard let self else { return }
                    if case .ready = st, let port = l.port?.rawValue {
                        let ip = Self.localWifiIPv4() ?? "127.0.0.1"
                        let url = "http://\(ip):\(port)/jam/\(self.token)"
                        self.joinUrl = url
                        self.qrImage = Self.generateQRCode(from: url)
                        self.isRunning = true
                    }
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            l.start(queue: .global(qos: .userInitiated))
            self.listener = l
        } catch {
            isRunning = false
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        joinUrl = ""
        qrImage = nil
    }

    nonisolated private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: .global(qos: .userInitiated))
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self, let data, let reqStr = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            Task {
                let response = await self.routeHttpRequest(reqStr)
                conn.send(content: response, completion: .contentProcessed { _ in
                    conn.cancel()
                })
            }
        }
    }

    nonisolated private func routeHttpRequest(_ raw: String) async -> Data {
        let lines = raw.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        guard parts.count >= 2 else { return httpResponse(status: "400 Bad Request", contentType: "text/plain", body: Data()) }
        let method = String(parts[0])
        let fullPath = String(parts[1])
        let pathOnly = fullPath.components(separatedBy: "?").first ?? fullPath
        let queryStr = fullPath.contains("?") ? (fullPath.components(separatedBy: "?").dropFirst().joined(separator: "?")) : ""

        if pathOnly.hasPrefix("/jam/") {
            let html = Self.guestPageHtml()
            return httpResponse(status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        }
        if pathOnly == "/api/state" {
            let stateObj = await MainActor.run { self.buildStateDict?() ?? [:] }
            let json = (try? JSONSerialization.data(withJSONObject: stateObj)) ?? Data("{}".utf8)
            return httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: json)
        }
        if pathOnly == "/api/search" {
            let q = queryParam("q", from: queryStr)
            let res = await CatalogEngine.shared.searchUnified(query: q, hideExplicit: false)
            let tracks = res.tracks.prefix(12).map { t -> [String: Any] in
                [
                    "id": t.id, "title": t.title, "artist": t.artist, "album": t.album,
                    "durationSec": t.durationSec, "thumbnailUrl": t.thumbnailUrl,
                    "previewUrl": t.previewUrl, "source": t.source
                ]
            }
            let json = (try? JSONSerialization.data(withJSONObject: ["tracks": tracks])) ?? Data("{}".utf8)
            return httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: json)
        }
        if method == "POST" && pathOnly == "/api/rpc" {
            let bodyPart = raw.components(separatedBy: "\r\n\r\n").dropFirst().joined(separator: "\r\n\r\n")
            let reqObj = (try? JSONSerialization.jsonObject(with: Data(bodyPart.utf8)) as? [String: Any]) ?? [:]
            let respObj = await MainActor.run { self.onRpcCommand?(reqObj) ?? ["ok": false] }
            let json = (try? JSONSerialization.data(withJSONObject: respObj)) ?? Data("{}".utf8)
            return httpResponse(status: "200 OK", contentType: "application/json; charset=utf-8", body: json)
        }
        return httpResponse(status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
    }

    nonisolated private func queryParam(_ name: String, from qs: String) -> String {
        for pair in qs.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 && String(kv[0]) == name {
                return String(kv[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
            }
        }
        return ""
    }

    nonisolated private func httpResponse(status: String, contentType: String, body: Data) -> Data {
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n\r\n"
        return Data(header.utf8) + body
    }

    nonisolated public static func generateQRCode(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    nonisolated public static func localWifiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let addr = current.pointee
            let name = String(cString: addr.ifa_name)
            if addr.ifa_addr.pointee.sa_family == UInt8(AF_INET) && (name == "en0" || name == "en1") {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(addr.ifa_addr, socklen_t(addr.ifa_addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
                let ip = String(cString: hostname)
                if !ip.isEmpty && ip != "127.0.0.1" { return ip }
            }
            ptr = addr.ifa_next
        }
        return nil
    }

    nonisolated private static func guestPageHtml() -> String {
        """
        <!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>MARVIN Jam</title>
        <style>body{margin:0;font-family:-apple-system,sans-serif;background:#050608;color:#f8fafd;padding:18px}
        .card{background:#0e1118;border:1px solid #222938;border-radius:14px;padding:14px;margin-bottom:14px}
        input{width:70%;padding:10px;border-radius:10px;border:1px solid #2c3446;background:#151a24;color:#fff}
        button{padding:10px 14px;border-radius:10px;border:none;background:#4f9fff;color:#050608;font-weight:700}
        .row{display:flex;justify-content:space-between;align-items:center;padding:8px 0;border-bottom:1px solid #1b2230}</style>
        </head><body>
        <h2>MARVIN · Session Jam</h2>
        <div class="card" id="now">Chargement…</div>
        <div class="card"><input id="q" placeholder="Ajouter un titre…"> <button onclick="search()">Chercher</button><div id="res"></div></div>
        <script>
        async function loadState(){const s=await (await fetch('/api/state')).json();
        const c=s.current?`<b>${s.current.title}</b><br><small>${s.current.artist}</small>`:'En attente de lecture';
        document.getElementById('now').innerHTML=c+(s.sharedControls?`<div style="margin-top:10px"><button onclick="ctrl('prev')">Préc</button> <button onclick="ctrl('toggle')">Play/Pause</button> <button onclick="ctrl('next')">Suiv</button></div>`:'');}
        async function search(){const q=document.getElementById('q').value;const r=await (await fetch('/api/search?q='+encodeURIComponent(q))).json();
        document.getElementById('res').innerHTML=(r.tracks||[]).map((t,i)=>`<div class="row"><div><b>${t.title}</b><br><small>${t.artist}</small></div><button onclick='add(${JSON.stringify(t).replace(/'/g,"&#39;")})'>+ Jam</button></div>`).join('');}
        async function add(t){await fetch('/api/rpc',{method:'POST',body:JSON.stringify({op:'add',name:'Invité Wi-Fi',track:t})});alert('Ajouté : '+t.title);loadState();}
        async function ctrl(a){await fetch('/api/rpc',{method:'POST',body:JSON.stringify({op:'control',action:a,name:'Invité Wi-Fi'})});loadState();}
        loadState();setInterval(loadState,4000);
        </script></body></html>
        """
    }
}
