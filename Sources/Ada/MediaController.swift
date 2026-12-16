import AppKit
import SwiftUI

/// Çalan medyayı birden fazla kaynaktan okur:
///  • Spotify ve Music uygulamaları (AppleScript)
///  • Tarayıcı sekmeleri: Spotify Web, YouTube, YouTube Music, SoundCloud… (Chrome, Brave, Edge, Arc, Safari)
///  • Sistem geneli "Şu an çalan" (deneysel, JXA)
/// Hepsi tek bir osascript çağrısında, arka planda toplanır.
@MainActor
final class MediaController: ObservableObject {
    enum Command: String {
        case toggle, next, prev

        var appleScript: String {
            switch self {
            case .toggle: return "playpause"
            case .next: return "next track"
            case .prev: return "previous track"
            }
        }
    }

    enum Kind: Equatable {
        case spotify, music
        case browser(app: String, ref: String)
        case system
    }

    struct Track: Equatable {
        var kind: Kind
        var source: String
        var bundleID: String?
        var title: String
        var artist: String
        var isPlaying: Bool
        var position: Double
        var duration: Double
        var artworkURL: String
        var stamp: Date
    }

    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var artworkColor: Color = AccentChoice.artwork.color
    @Published private(set) var blockedBrowsers: [String] = []

    var isPlaying: Bool { track?.isPlaying ?? false }

    /// Anlık konum (iki okuma arasını tahminle doldurur → akıcı ilerleme çubuğu)
    func position(at date: Date) -> Double {
        guard let track else { return 0 }
        var p = track.position
        if track.isPlaying { p += date.timeIntervalSince(track.stamp) }
        return track.duration > 0 ? min(max(p, 0), track.duration) : max(p, 0)
    }

    private let settings: AdaSettings
    private var loop: Task<Void, Never>?
    private var polling = false
    private var artKey = ""
    private var systemArtwork: Data?

    init(settings: AdaSettings) {
        self.settings = settings
    }

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.poll()
                let interval = max(0.3, self.settings.pollInterval)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    // MARK: - Kontroller

    func playPause() { send(.toggle) }
    func next() { send(.next) }
    func previous() { send(.prev) }

    private func send(_ command: Command) {
        guard var t = track else { return }
        if command == .toggle {
            // Anında tepki: önce arayüzü güncelle
            t.position = position(at: Date())
            t.stamp = Date()
            t.isPlaying.toggle()
            track = t
        }
        let kind = t.kind
        Task {
            var handled = false
            switch kind {
            case .spotify:
                handled = await ScriptRunner.run("tell application \"Spotify\" to \(command.appleScript)") != nil
            case .music:
                handled = await ScriptRunner.run("tell application \"Music\" to \(command.appleScript)") != nil
            case .browser(let app, let ref):
                let out = await ScriptRunner.run(Self.browserControlScript(app: app, ref: ref, command: command))
                handled = out == "ok"
            case .system:
                handled = false
            }
            if !handled { MediaKeys.send(command) }
            try? await Task.sleep(nanoseconds: 400_000_000)
            await self.poll()
        }
    }

    // MARK: - Okuma

    func poll() async {
        guard !polling else { return }
        polling = true
        defer { polling = false }

        var found: [Track] = []
        var blocked: [String] = []

        if let script = combinedScript(), let out = await ScriptRunner.run(script) {
            for line in out.components(separatedBy: "\n") {
                if let t = parseLine(line, blocked: &blocked) { found.append(t) }
            }
        }

        if settings.useSystemMedia, !found.contains(where: { $0.isPlaying }) {
            if let t = await systemTrack() { found.append(t) }
        }

        let uniqueBlocked = Array(Set(blocked)).sorted()
        if uniqueBlocked != blockedBrowsers { blockedBrowsers = uniqueBlocked }

        apply(pick(from: found))
    }

    private func pick(from found: [Track]) -> Track? {
        if let playing = found.first(where: { $0.isPlaying }) { return playing }
        if let current = track, let same = found.first(where: { $0.kind == current.kind }) { return same }
        return found.first(where: { $0.kind == .spotify || $0.kind == .music }) ?? found.first
    }

    private func apply(_ new: Track?) {
        guard let new else {
            if track != nil {
                track = nil
                artwork = nil
                artKey = ""
            }
            return
        }
        track = new
        let key = "\(new.source)|\(new.title)|\(new.artist)"
        if key != artKey {
            artKey = key
            loadArtwork(for: new, key: key)
        }
    }

    private func loadArtwork(for t: Track, key: String) {
        switch t.kind {
        case .music:
            Task {
                let path = NSTemporaryDirectory() + "ada_artwork"
                let script = """
                tell application "Music" to set d to raw data of artwork 1 of current track
                set f to open for access (POSIX file "\(path)") with write permission
                set eof f to 0
                write d to f
                close access f
                return "ok"
                """
                let ok = await ScriptRunner.run(script) == "ok"
                guard self.artKey == key else { return }
                self.setArtwork(ok ? NSImage(contentsOfFile: path) : nil)
            }
        case .system:
            setArtwork(systemArtwork.flatMap { NSImage(data: $0) })
        default:
            guard let url = URL(string: t.artworkURL), url.scheme?.hasPrefix("http") == true else {
                setArtwork(nil)
                return
            }
            Task {
                let result = try? await URLSession.shared.data(from: url)
                guard self.artKey == key else { return }
                self.setArtwork(result.flatMap { NSImage(data: $0.0) })
            }
        }
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        if let color = image?.vibrantAverageColor { artworkColor = color }
    }

    // MARK: - Ayrıştırma

    private struct WebInfo: Decodable {
        let t: String
        let a: String
        let p: Bool
        let pos: Double
        let dur: Double
        let art: String
    }

    private struct SystemInfo: Decodable {
        let t: String
        let a: String
        let p: Bool
        let pos: Double
        let dur: Double
        let art: String
        let app: String
    }

    private func parseLine(_ line: String, blocked: inout [String]) -> Track? {
        let f = line.components(separatedBy: "|~|")
        guard let head = f.first else { return nil }
        let now = Date()

        if head == "APP", f.count >= 8 {
            let isSpotify = f[1] == "spotify"
            return Track(kind: isSpotify ? .spotify : .music,
                         source: isSpotify ? "Spotify" : "Music",
                         bundleID: isSpotify ? "com.spotify.client" : "com.apple.Music",
                         title: f[3],
                         artist: f[4],
                         isPlaying: f[2] == "playing",
                         position: Self.number(f[6]),
                         duration: Self.number(f[7]),
                         artworkURL: f[5],
                         stamp: now)
        }

        if head == "WEB", f.count >= 5 {
            let app = f[1], ref = f[2], url = f[3]
            let payload = f[4...].joined(separator: "|~|")
            if payload == "ERR" {
                blocked.append(app)
                return nil
            }
            guard let data = payload.data(using: .utf8),
                  let info = try? JSONDecoder().decode(WebInfo.self, from: data),
                  !info.t.isEmpty else { return nil }
            return Track(kind: .browser(app: app, ref: ref),
                         source: "\(Self.siteName(url)) · \(Self.shortName(app))",
                         bundleID: Browser.bundleID(for: app),
                         title: info.t,
                         artist: info.a,
                         isPlaying: info.p,
                         position: info.pos,
                         duration: info.dur,
                         artworkURL: info.art,
                         stamp: now)
        }
        return nil
    }

    private func systemTrack() async -> Track? {
        guard let out = await ScriptRunner.run(Self.systemJXA, language: "JavaScript"),
              let data = out.data(using: .utf8),
              let info = try? JSONDecoder().decode(SystemInfo.self, from: data),
              !info.t.isEmpty else { return nil }
        if !info.art.isEmpty { systemArtwork = Data(base64Encoded: info.art) }
        return Track(kind: .system,
                     source: info.app.isEmpty ? "Sistem" : info.app,
                     bundleID: nil,
                     title: info.t,
                     artist: info.a,
                     isPlaying: info.p,
                     position: info.pos,
                     duration: info.dur,
                     artworkURL: "",
                     stamp: Date())
    }

    private static func number(_ s: String) -> Double {
        // Türkçe locale'de AppleScript "12,5" dönebiliyor
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private static func siteName(_ url: String) -> String {
        let host = URL(string: url)?.host ?? url
        if host.contains("spotify") { return "Spotify Web" }
        if host.contains("music.youtube") { return "YouTube Music" }
        if host.contains("youtube") { return "YouTube" }
        if host.contains("soundcloud") { return "SoundCloud" }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    private static func shortName(_ app: String) -> String {
        switch app {
        case "Google Chrome": return "Chrome"
        case "Brave Browser": return "Brave"
        case "Microsoft Edge": return "Edge"
        default: return app
        }
    }

    // MARK: - Script üretimi

    private func combinedScript() -> String? {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        var sections: [String] = []

        if settings.useSpotifyApp, running.contains("com.spotify.client") {
            sections.append(Self.spotifySection)
        }
        if settings.useMusicApp, running.contains("com.apple.Music") {
            sections.append(Self.musicSection)
        }
        if settings.useBrowsers {
            let cond = settings.browserSiteList
                .map { "u contains \"\($0)\"" }
                .joined(separator: " or ")
            if !cond.isEmpty {
                for b in Browser.all where running.contains(b.bundleID) {
                    sections.append(b.isSafari
                                    ? Self.safariSection(cond: cond)
                                    : Self.chromiumSection(app: b.name, cond: cond))
                }
            }
        }

        guard !sections.isEmpty else { return nil }
        return "set out to \"\"\n" + sections.joined(separator: "\n") + "\nreturn out"
    }

    private static let spotifySection = """
    try
        tell application "Spotify"
            if player state is not stopped then
                set t to current track
                set out to out & "APP|~|spotify|~|" & (player state as text) & "|~|" & (name of t) & "|~|" & (artist of t) & "|~|" & (artwork url of t) & "|~|" & (player position as text) & "|~|" & (((duration of t) / 1000) as text) & linefeed
            end if
        end tell
    end try
    """

    private static let musicSection = """
    try
        tell application "Music"
            if player state is not stopped then
                set t to current track
                set out to out & "APP|~|music|~|" & (player state as text) & "|~|" & (name of t) & "|~|" & (artist of t) & "|~|" & "" & "|~|" & (player position as text) & "|~|" & ((duration of t) as text) & linefeed
            end if
        end tell
    end try
    """

    private static func chromiumSection(app: String, cond: String) -> String {
        """
        try
            tell application "\(app)"
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if \(cond) then
                            set r to "ERR"
                            try
                                set r to (execute t javascript "\(readJS)") as text
                            end try
                            set out to out & "WEB|~|\(app)|~|" & (id of t as text) & "|~|" & u & "|~|" & r & linefeed
                        end if
                    end repeat
                end repeat
            end tell
        end try
        """
    }

    private static func safariSection(cond: String) -> String {
        """
        try
            tell application "Safari"
                set wi to 0
                repeat with w in windows
                    set wi to wi + 1
                    try
                        set ti to 0
                        repeat with t in tabs of w
                            set ti to ti + 1
                            set u to URL of t
                            if u is not missing value then
                                if \(cond) then
                                    set r to "ERR"
                                    try
                                        set r to (do JavaScript "\(readJS)" in t) as text
                                    end try
                                    set out to out & "WEB|~|Safari|~|" & (wi as text) & "," & (ti as text) & "|~|" & u & "|~|" & r & linefeed
                                end if
                            end if
                        end repeat
                    end try
                end repeat
            end tell
        end try
        """
    }

    private static func browserControlScript(app: String, ref: String, command: Command) -> String {
        let js = controlJS.replacingOccurrences(of: "CMD", with: command.rawValue)
        if app == "Safari" {
            let p = ref.split(separator: ",")
            guard p.count == 2 else { return "return \"none\"" }
            return "tell application \"Safari\" to return (do JavaScript \"\(js)\" in tab \(p[1]) of window \(p[0])) as text"
        }
        return """
        tell application "\(app)"
            repeat with w in windows
                repeat with t in tabs of w
                    if (id of t as text) is "\(ref)" then
                        return (execute t javascript "\(js)") as text
                    end if
                end repeat
            end repeat
        end tell
        return "none"
        """
    }

    // Not: Bu JS'ler AppleScript string'i içine gömülüyor → içinde çift tırnak ve ters bölü YOK.

    /// Sekmedeki medya bilgisini JSON olarak döndürür (Media Session API + DOM)
    private static let readJS = "(function(){try{var ms=navigator.mediaSession;var md=ms&&ms.metadata;var els=Array.prototype.slice.call(document.querySelectorAll('video,audio'));var el=null;for(var i=0;i<els.length;i++){if(!els[i].paused){el=els[i];break;}}if(!el&&els.length)el=els[0];var h=location.hostname;var playing=false,pos=0,dur=0,title='',artist='',art='';if(md){title=md.title||'';artist=md.artist||'';var aw=md.artwork||[];if(aw.length)art=aw[aw.length-1].src||'';}if(ms&&ms.playbackState==='playing')playing=true;if(el){if(!el.paused)playing=true;pos=el.currentTime||0;dur=el.duration||0;}var sec=function(n){if(!n)return 0;var parts=n.textContent.trim().replace('-','').split(':');var v=0;for(var j=0;j<parts.length;j++){v=v*60+(parseInt(parts[j],10)||0);}return v;};if(h.indexOf('spotify')>=0){var b=document.querySelector('[data-testid=control-button-playpause]');if(b){var l=(b.getAttribute('aria-label')||'').toLowerCase();playing=l.indexOf('pause')>=0||l.indexOf('duraklat')>=0;}var pp=document.querySelector('[data-testid=playback-position]');var dd=document.querySelector('[data-testid=playback-duration]');if(pp)pos=sec(pp);if(dd)dur=sec(dd);}if(!md&&!(el&&el.currentTime>0))return '';if(!title)title=document.title;if(!isFinite(pos))pos=0;if(!isFinite(dur))dur=0;return JSON.stringify({t:title,a:artist,p:playing,pos:pos,dur:dur,art:art});}catch(e){return '';}})()"

    /// Siteye özel butonlara tıklar; yoksa <video>/<audio> elemanını kontrol eder
    private static let controlJS = "(function(c){var h=location.hostname;var map={'spotify':['[data-testid=control-button-playpause]','[data-testid=control-button-skip-forward]','[data-testid=control-button-skip-back]'],'music.youtube':['#play-pause-button','.next-button','.previous-button'],'youtube':['.ytp-play-button','.ytp-next-button',''],'soundcloud':['.playControl','.skipControl__next','.skipControl__previous']};var idx=c==='toggle'?0:(c==='next'?1:2);var keys=['music.youtube','spotify','soundcloud','youtube'];for(var i=0;i<keys.length;i++){if(h.indexOf(keys[i])>=0){var s=map[keys[i]][idx];var b=s?document.querySelector(s):null;if(b){b.click();return 'ok';}break;}}var els=Array.prototype.slice.call(document.querySelectorAll('video,audio'));var el=null;for(var j=0;j<els.length;j++){if(!els[j].paused){el=els[j];break;}}if(!el&&els.length)el=els[0];if(!el)return 'none';if(idx===0){if(el.paused){el.play();}else{el.pause();}}else if(idx===1){el.currentTime=Math.min(el.duration||0,el.currentTime+10);}else{el.currentTime=Math.max(0,el.currentTime-10);}return 'ok';})('CMD')"

    /// Sistem geneli Şu An Çalan (MediaRemote, deneysel). osascript Apple imzalı olduğu için erişebiliyor.
    private static let systemJXA = """
    ObjC.import('Foundation');
    function run() {
      try {
        var b = $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/');
        b.load;
        var R = $.NSClassFromString('MRNowPlayingRequest');
        if (!R || R.isNil()) return '';
        var item = R.localNowPlayingItem;
        if (!item || item.isNil()) return '';
        var info = item.nowPlayingInfo;
        if (!info || info.isNil()) return '';
        function g(k) { var v = info.objectForKey(k); return (v && !v.isNil()) ? ObjC.unwrap(v) : null; }
        var app = '';
        try { var p = R.localNowPlayingPlayerPath; app = ObjC.unwrap(p.client.displayName) || ObjC.unwrap(p.client.bundleIdentifier) || ''; } catch (e) {}
        var art = '';
        try { var d = info.objectForKey('kMRMediaRemoteNowPlayingInfoArtworkData'); if (d && !d.isNil()) art = ObjC.unwrap(d.base64EncodedStringWithOptions(0)); } catch (e) {}
        return JSON.stringify({
          t: g('kMRMediaRemoteNowPlayingInfoTitle') || '',
          a: g('kMRMediaRemoteNowPlayingInfoArtist') || '',
          p: !!R.localIsPlaying,
          pos: Number(g('kMRMediaRemoteNowPlayingInfoElapsedTime') || 0),
          dur: Number(g('kMRMediaRemoteNowPlayingInfoDuration') || 0),
          art: art,
          app: String(app)
        });
      } catch (e) { return ''; }
    }
    """
}

// MARK: - Tarayıcılar

struct Browser {
    let name: String
    let bundleID: String
    var isSafari: Bool { bundleID == "com.apple.Safari" }

    static let all: [Browser] = [
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome"),
        Browser(name: "Brave Browser", bundleID: "com.brave.Browser"),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac"),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser"),
        Browser(name: "Safari", bundleID: "com.apple.Safari")
    ]

    static func bundleID(for name: String) -> String? {
        all.first(where: { $0.name == name })?.bundleID
    }
}

// MARK: - Kapak rengi

extension NSImage {
    /// Kapağın ortalama rengini canlı ve parlak hale getirip döndürür
    var vibrantAverageColor: Color? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress,
                                      width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var r = 0.0, g = 0.0, b = 0.0, weight = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let pr = Double(pixels[i]) / 255, pg = Double(pixels[i + 1]) / 255, pb = Double(pixels[i + 2]) / 255
            // Doygun pikseller daha çok ağırlık alsın (gri/siyah arka planlar rengi öldürmesin)
            let sat = max(pr, pg, pb) - min(pr, pg, pb)
            let w = 0.15 + sat * 2
            r += pr * w; g += pg * w; b += pb * w; weight += w
        }
        guard weight > 0 else { return nil }

        let ns = NSColor(srgbRed: r / weight, green: g / weight, blue: b / weight, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return Color(hue: Double(h),
                     saturation: min(1, Double(s) * 1.35 + 0.12),
                     brightness: max(0.78, Double(v)))
    }
}
