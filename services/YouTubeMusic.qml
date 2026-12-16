pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    readonly property string scriptPath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ytmusic/ytmusic.py`
    readonly property string bridgePath: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/ytmusic/mpv_bridge.py`

    property bool active: false
    property bool initialized: false
    property bool loadingHome: false
    property bool searching: false
    property bool loadingPlaylist: false
    property bool resolvingStream: false
    property bool importingAuth: false

    property string statusMessage: ""
    property string errorMessage: ""

    property var account: ({
        loggedIn: false,
        name: "",
        handle: "",
        avatar: "",
        hasCookies: false,
        ytdlpPath: "",
        mpvPath: "",
        hasYtmRs: false
    })

    property var listenAgain: []
    property var onRepeat: []
    property var mixes: []
    property var playlists: []
    property var downloads: []

    property var searchResults: []
    property string searchQuery: ""
    property string searchFilter: "all"

    property var openedPlaylist: null
    property var queue: []
    property int queueIndex: -1
    readonly property var currentTrack: (root.queueIndex >= 0 && root.queueIndex < root.queue.length) ? root.queue[root.queueIndex] : null

    property bool isPlaying: false
    property real position: 0
    property real duration: 0
    property real volume: 1.0
    property bool _bridgeReady: false
    property string _pendingStreamUrl: ""
    property int _resolveNonce: 0

    // MPRIS-compatible adapter consumed by SidebarPlayerControl, LyricsService, and bar widgets
    readonly property QtObject playerAdapter: QtObject {
        id: adapter
        readonly property string identity: "YouTube Music"
        readonly property string desktopEntry: "youtube-music"
        readonly property string trackTitle: root.currentTrack?.title ?? ""
        readonly property string trackArtist: root.currentTrack?.artist ?? ""
        readonly property string trackAlbum: root.currentTrack?.album ?? "YouTube Music"
        readonly property string trackArtUrl: root.currentTrack?.thumbnail ?? ""
        readonly property bool isPlaying: root.isPlaying
        readonly property int playbackState: root.isPlaying ? MprisPlaybackState.Playing : MprisPlaybackState.Paused
        property real position: root.position
        readonly property real length: root.duration > 0 ? root.duration : (root.currentTrack?.durationSec ?? 0)
        readonly property bool canSeek: root.currentTrack !== null && length > 0
        readonly property bool canTogglePlaying: root.currentTrack !== null
        readonly property bool canGoNext: root.currentTrack !== null
        readonly property bool canGoPrevious: root.currentTrack !== null
        property real volume: root.volume
        property bool _syncingPosition: false
        property bool _syncingVolume: false

        function togglePlaying() { root.togglePlaying() }
        function next() { root.next() }
        function previous() { root.previous() }
        function seekTo(pos) { root.seek(pos) }

        onVolumeChanged: {
            if (!adapter._syncingVolume) {
                root.setVolume(adapter.volume)
            }
        }
    }

    onPositionChanged: {
        adapter._syncingPosition = true
        adapter.position = root.position
        adapter._syncingPosition = false
    }

    onVolumeChanged: {
        adapter._syncingVolume = true
        adapter.volume = root.volume
        adapter._syncingVolume = false
    }

    function ensureInitialized() {
        if (!root.initialized) {
            root.initialized = true
            root.refreshHome()
        }
    }

    function _sendBridge(obj) {
        if (!bridgeProc.running) {
            bridgeProc.running = true
            return
        }
        bridgeProc.write(JSON.stringify(obj) + "\n")
    }

    function _loadIntoBridge(url) {
        if (!bridgeProc.running) {
            root._pendingStreamUrl = url
            bridgeProc.running = true
            return
        }
        if (!root._bridgeReady) {
            root._pendingStreamUrl = url
            return
        }
        root._pendingStreamUrl = ""
        root._sendBridge({ cmd: "load", url: url, volume: root.volume })
    }

    function refreshHome() {
        if (homeProc.running) return
        root.loadingHome = true
        root.errorMessage = ""
        homeProc.running = true
    }

    function search(query, filterName) {
        const trimmed = (query ?? "").trim()
        root.searchQuery = trimmed
        if (filterName !== undefined) root.searchFilter = filterName
        if (trimmed.length === 0) {
            root.searchResults = []
            root.searching = false
            return
        }
        searchProc.running = false
        root.searching = true
        root.errorMessage = ""
        searchProc.command = ["python3", root.scriptPath, "search", trimmed, root.searchFilter]
        searchProc.running = true
    }

    function openPlaylist(item) {
        if (!item) return
        const targetId = item.browseId || item.playlistId || ""
        if (!targetId) return
        playlistProc.running = false
        root.loadingPlaylist = true
        root.errorMessage = ""
        root.openedPlaylist = {
            id: targetId,
            title: item.title ?? "Playlist",
            subtitle: item.artist ?? "",
            thumbnail: item.thumbnail ?? "",
            tracks: []
        }
        playlistProc.command = ["python3", root.scriptPath, "playlist", targetId]
        playlistProc.running = true
    }

    function closePlaylist() {
        root.openedPlaylist = null
    }

    function playItem(item, listContext, indexInList) {
        if (!item) return
        if (item.type === "playlist" || item.type === "album") {
            root.openPlaylist(item)
            return
        }
        if (!item.videoId) return

        root.active = true
        const songsOnly = Array.isArray(listContext)
            ? listContext.filter(t => t && t.videoId)
            : []
        if (songsOnly.length > 0) {
            const foundIdx = songsOnly.findIndex(t => t.videoId === item.videoId)
            root.queue = songsOnly
            root.queueIndex = foundIdx >= 0 ? foundIdx : 0
        } else {
            root.queue = [item]
            root.queueIndex = 0
            root.fetchUpNext(item.videoId, item.playlistId ?? "")
        }
        root._resolveAndPlay(root.currentTrack)
    }

    function playPlaylistTracks(tracks, startIndex) {
        const songs = (tracks ?? []).filter(t => t && t.videoId)
        if (songs.length === 0) return
        root.active = true
        root.queue = songs
        root.queueIndex = Math.max(0, Math.min(startIndex ?? 0, songs.length - 1))
        root._resolveAndPlay(root.currentTrack)
    }

    function enqueue(item) {
        if (!item || !item.videoId) return
        const nextQueue = root.queue.slice()
        nextQueue.push(item)
        root.queue = nextQueue
        if (root.queueIndex < 0) {
            root.active = true
            root.queueIndex = 0
            root._resolveAndPlay(root.currentTrack)
        } else {
            root.statusMessage = Translation.tr("Added \"%1\" to queue").arg(item.title ?? "track")
        }
    }

    function playQueueIndex(idx) {
        if (idx < 0 || idx >= root.queue.length) return
        root.active = true
        root.queueIndex = idx
        root._resolveAndPlay(root.currentTrack)
    }

    function removeFromQueue(idx) {
        if (idx < 0 || idx >= root.queue.length) return
        const nextQueue = root.queue.slice()
        nextQueue.splice(idx, 1)
        if (nextQueue.length === 0) {
            root.stop()
            root.queue = []
            root.queueIndex = -1
            return
        }
        if (idx < root.queueIndex) {
            root.queue = nextQueue
            root.queueIndex -= 1
        } else if (idx === root.queueIndex) {
            const newIdx = Math.min(idx, nextQueue.length - 1)
            root.queue = nextQueue
            root.queueIndex = newIdx
            root._resolveAndPlay(root.currentTrack)
        } else {
            root.queue = nextQueue
        }
    }

    function fetchUpNext(videoId, playlistId) {
        if (!videoId) return
        nextProc.running = false
        nextProc.command = ["python3", root.scriptPath, "next", videoId, playlistId ?? ""]
        nextProc.running = true
    }

    function _resolveAndPlay(track) {
        if (!track || !track.videoId) return
        root._resolveNonce += 1
        const myNonce = root._resolveNonce
        resolveProc.running = false
        resolveProc.targetNonce = myNonce
        resolveProc.targetTitle = track.title ?? ""
        root.resolvingStream = true
        root.errorMessage = ""
        root.position = 0
        root.duration = track.durationSec ?? 0
        resolveProc.command = ["python3", root.scriptPath, "resolve", track.videoId]
        resolveProc.running = true
    }

    function togglePlaying() {
        if (!root.currentTrack) return
        root.active = true
        if (!bridgeProc.running) {
            root._resolveAndPlay(root.currentTrack)
            return
        }
        root._sendBridge({ cmd: "toggle" })
    }

    function next() {
        if (root.queue.length === 0) return
        if (root.queueIndex + 1 < root.queue.length) {
            root.queueIndex += 1
            root._resolveAndPlay(root.currentTrack)
            if (root.queue.length - root.queueIndex <= 2 && root.currentTrack?.videoId) {
                root.fetchUpNext(root.currentTrack.videoId, root.currentTrack.playlistId ?? "")
            }
        } else if (root.currentTrack?.videoId) {
            root.fetchUpNext(root.currentTrack.videoId, root.currentTrack.playlistId ?? "")
        }
    }

    function previous() {
        if (root.queue.length === 0) return
        if (root.position > 4 && bridgeProc.running) {
            root.seek(0)
            return
        }
        if (root.queueIndex > 0) {
            root.queueIndex -= 1
            root._resolveAndPlay(root.currentTrack)
        } else {
            root.seek(0)
        }
    }

    function seek(pos) {
        const clamped = Math.max(0, Math.min(pos, root.duration > 0 ? root.duration : pos))
        root.position = clamped
        root._sendBridge({ cmd: "seek", pos: clamped })
    }

    function setVolume(val) {
        const clamped = Math.max(0, Math.min(1, val))
        root.volume = clamped
        if (bridgeProc.running && root._bridgeReady) {
            root._sendBridge({ cmd: "volume", val: clamped })
        }
    }

    function stop() {
        root.isPlaying = false
        root.position = 0
        if (bridgeProc.running) {
            root._sendBridge({ cmd: "stop" })
        }
    }

    function importBrowserCookies(browserName) {
        if (authProc.running) return
        root.importingAuth = true
        root.errorMessage = ""
        authProc.command = ["python3", root.scriptPath, "import-browser", browserName]
        authProc.running = true
    }

    function saveCookiesText(rawText) {
        if (cookieSaveProc.running) return
        root.importingAuth = true
        root.errorMessage = ""
        cookieSaveProc.cookiePayload = rawText
        cookieSaveProc.stdinEnabled = true
        cookieSaveProc.running = true
    }

    function logout() {
        if (authProc.running) return
        root.importingAuth = true
        authProc.command = ["python3", root.scriptPath, "logout"]
        authProc.running = true
    }

    Process {
        id: bridgeProc
        command: ["python3", root.bridgePath]
        stdinEnabled: true
        running: false
        stdout: SplitParser {
            onRead: line => {
                const trimmed = line.trim()
                if (!trimmed) return
                try {
                    const msg = JSON.parse(trimmed)
                    if (msg.event === "ready") {
                        root._bridgeReady = true
                        if (root._pendingStreamUrl) {
                            root._loadIntoBridge(root._pendingStreamUrl)
                        }
                    } else if (msg.event === "state") {
                        root.isPlaying = Boolean(msg.playing)
                        root.position = Number(msg.pos ?? 0)
                        root.duration = Number(msg.dur ?? 0)
                        if (typeof msg.volume === "number") {
                            root.volume = msg.volume
                        }
                    } else if (msg.event === "eof") {
                        root.isPlaying = false
                        root.next()
                    } else if (msg.event === "error") {
                        root.errorMessage = String(msg.msg ?? "mpv error")
                    }
                } catch (e) {}
            }
        }
        onExited: {
            root._bridgeReady = false
            root.isPlaying = false
        }
    }

    Process {
        id: homeProc
        command: ["python3", root.scriptPath, "home"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingHome = false
                try {
                    const data = JSON.parse(text)
                    if (data.account) {
                        root.account = Object.assign({}, root.account, data.account, {
                            ytdlpPath: data.ytdlpAvailable ? "ok" : "",
                            mpvPath: data.mpvAvailable ? "ok" : ""
                        })
                    }
                    root.listenAgain = data.listenAgain ?? []
                    root.onRepeat = data.onRepeat ?? []
                    root.mixes = data.mixes ?? []
                    root.playlists = data.playlists ?? []
                    root.downloads = data.downloads ?? []
                    if (data.error && root.listenAgain.length === 0 && root.mixes.length === 0) {
                        root.errorMessage = data.error
                    }
                } catch (e) {
                    root.errorMessage = "Failed to parse YouTube Music home feed"
                }
            }
        }
    }

    Process {
        id: searchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.searching = false
                try {
                    const data = JSON.parse(text)
                    root.searchResults = data.items ?? []
                    if (!data.ok && data.error) root.errorMessage = data.error
                } catch (e) {
                    root.errorMessage = "Search failed"
                }
            }
        }
    }

    Process {
        id: playlistProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingPlaylist = false
                try {
                    const data = JSON.parse(text)
                    if (data.ok) {
                        root.openedPlaylist = data
                    } else {
                        root.errorMessage = data.error ?? "Could not load playlist"
                    }
                } catch (e) {
                    root.errorMessage = "Failed to parse playlist"
                }
            }
        }
    }

    Process {
        id: nextProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text)
                    const extra = data.tracks ?? []
                    if (extra.length === 0) return
                    const seen = new Set(root.queue.map(t => t.videoId))
                    const appended = root.queue.slice()
                    for (const t of extra) {
                        if (t.videoId && !seen.has(t.videoId)) {
                            seen.add(t.videoId)
                            appended.push(t)
                        }
                    }
                    root.queue = appended
                } catch (e) {}
            }
        }
    }

    Process {
        id: resolveProc
        property int targetNonce: 0
        property string targetTitle: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (resolveProc.targetNonce !== root._resolveNonce) return
                root.resolvingStream = false
                try {
                    const data = JSON.parse(text)
                    if (data.ok && data.url) {
                        root._loadIntoBridge(data.url)
                    } else {
                        root.errorMessage = data.error ?? "Failed to resolve stream"
                    }
                } catch (e) {
                    root.errorMessage = "Failed to resolve stream"
                }
            }
        }
    }

    Process {
        id: authProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.importingAuth = false
                try {
                    const data = JSON.parse(text)
                    if (data.ok) {
                        if (data.account) root.account = data.account
                        root.refreshHome()
                    } else {
                        root.errorMessage = data.error ?? "Account update failed"
                    }
                } catch (e) {
                    root.errorMessage = "Account update failed"
                }
            }
        }
    }

    Process {
        id: cookieSaveProc
        property string cookiePayload: ""
        command: ["python3", root.scriptPath, "save-cookies"]
        stdinEnabled: true
        onRunningChanged: {
            if (cookieSaveProc.running) {
                cookieSaveProc.write(cookieSaveProc.cookiePayload)
                cookieSaveProc.stdinEnabled = false
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                root.importingAuth = false
                try {
                    const data = JSON.parse(text)
                    if (data.ok) {
                        if (data.account) root.account = data.account
                        root.refreshHome()
                    } else {
                        root.errorMessage = data.error ?? "Failed to save cookies"
                    }
                } catch (e) {
                    root.errorMessage = "Failed to save cookies"
                }
            }
        }
    }
}
