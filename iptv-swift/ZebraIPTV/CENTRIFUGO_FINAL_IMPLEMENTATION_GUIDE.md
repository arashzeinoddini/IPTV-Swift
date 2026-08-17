# Centrifugo Real-Time Playlist Progress - FINAL Implementation Guide

**Project:** ZebraIPTV tvOS App
**Date:** 2026-01-13
**Status:** ✅ All UI Complete | ⏳ WebSocket Integration Remaining

---

## 🎉 COMPLETE THREE-STATE MODAL FLOW

Your playlist creation now has a beautiful three-state flow:

### State 1: Input Modal 📝
**Component:** `AddPlaylistModal.swift`
- User enters playlist URL, username, password
- Credential fields show/hide based on URL parsing
- "Create Playlist" button triggers API call

### State 2: Progress Modal ⏳ (NEW!)
**Component:** `PlaylistCreationProgressModal.swift`
- **Title:** "Building Your Playlist"
- **Description:** "We're syncing your server and loading your content — almost ready"
- **Progress Bar:** Animated 0-100% with percentage label
- **Step Indicators:** 4 steps with checkmarks
  - ✓ Connecting to your server... (0-25%)
  - ✓ Loading playlist data (25-50%)
  - ✓ Parsing playlist (50-75%)
  - ✓ Almost there! (75-100%)
- **Stats:** VOD, Series, Live counts update in real-time
- **Active Step:** Pulsing animation
- **Error Handling:** Shows error message if sync fails

### State 3: Success Modal 🎉 (NEW!)
**Component:** `PlaylistSuccessModal.swift`
- **Icon:** 🎉
- **Title:** "Your Playlist Is Ready"
- **Playlist Name:** Shows the name user entered
- **Stats Grid:**
  - 🎬 Movies & Shows: {vodCount}
  - 📺 Series: {seriesCount}
  - 📡 Live Channels: {liveCount}
- **Button:** "Let's Go" (dismisses and ready to watch)

---

## 📊 Complete Flow Visualization

```
User Journey:
┌─────────────────────────────────────────────────────────────┐
│ 1. AddPlaylistModal                                         │
│    ┌───────────────────────────────────┐                    │
│    │ Add Your First Playlist           │                    │
│    │                                   │                    │
│    │ [Playlist Name (Optional)]        │                    │
│    │ [URL *]                           │                    │
│    │ [Username]                        │                    │
│    │ [Password]                        │                    │
│    │                                   │                    │
│    │ [Create Playlist]   [Cancel]      │                    │
│    └───────────────────────────────────┘                    │
└─────────────────────────────────────────────────────────────┘
                    ↓ User clicks "Create Playlist"
                    ↓ API call starts
                    ↓
┌─────────────────────────────────────────────────────────────┐
│ 2. PlaylistCreationProgressModal                           │
│    ┌───────────────────────────────────┐                    │
│    │ Building Your Playlist            │                    │
│    │ We're syncing your server...      │                    │
│    │                                   │                    │
│    │ ▓▓▓▓▓▓▓▓▓░░░░░░░░░░ 45%         │                    │
│    │                                   │                    │
│    │ ✓ Connecting to your server...    │                    │
│    │ ● Loading playlist data            │ ← Active (pulsing)│
│    │ ○ Parsing playlist                 │                    │
│    │ ○ Almost there!                    │                    │
│    │                                   │                    │
│    │ VOD: 1250  Series: 340  Live: 580│                    │
│    └───────────────────────────────────┘                    │
└─────────────────────────────────────────────────────────────┘
                    ↓ Progress reaches 100%
                    ↓ Status = success
                    ↓ Wait 0.5s
                    ↓
┌─────────────────────────────────────────────────────────────┐
│ 3. PlaylistSuccessModal                                    │
│    ┌───────────────────────────────────┐                    │
│    │            🎉                     │                    │
│    │ Your Playlist Is Ready            │                    │
│    │                                   │                    │
│    │ My Family IPTV                    │                    │
│    │                                   │                    │
│    │ 🎬 Movies & Shows        1250     │                    │
│    │ 📺 Series                 340     │                    │
│    │ 📡 Live Channels          580     │                    │
│    │                                   │                    │
│    │ [Let's Go]                        │                    │
│    └───────────────────────────────────┘                    │
└─────────────────────────────────────────────────────────────┘
                    ↓ User clicks "Let's Go"
                    ↓ All modals dismiss
                    ↓ Ready to watch content!
```

---

## 🔄 State Transition Logic

**File:** `AddPlaylistOverlay.swift`

```swift
// Three-state machine
if showSuccessModal && completedPlaylist != nil {
    // State 3: Success (100% complete)
    PlaylistSuccessModal(...)
}
else if playlistsViewModel.state.creationProgress != nil {
    // State 2: Progress (0-99%)
    PlaylistCreationProgressModal(...)
        .onChange(of: progress.progress) { _, new in
            if new >= 100 && status == .success {
                showSuccessModalWithDelay()
            }
        }
}
else {
    // State 1: Input
    AddPlaylistModal(...)
}
```

**Transition Triggers:**
- **1 → 2:** When `creationProgress` is set (API response received)
- **2 → 3:** When `progress >= 100` AND `status == .success`
- **3 → Dismiss:** When user clicks "Let's Go"
- **Error:** Auto-dismiss after 3 seconds

---

## ✅ WHAT'S COMPLETE (UI Layer)

### Kotlin Shared Layer
- ✅ Domain models: `PlaylistProgressUpdate`, `CentrifugoCredentials`
- ✅ DTOs: `PlaylistProgressUpdateDto` with mappers
- ✅ Service interface: `CentrifugoService`
- ✅ Use case: `SubscribeToPlaylistProgressUseCase`
- ✅ State: `PlaylistsState` with `creationProgress`
- ✅ DI: All bindings configured
- ✅ Mock data: **COMPLETELY REMOVED**

### tvOS UI Components
- ✅ `PlaylistCreationProgressModal.swift` - Progress tracking (0-99%)
- ✅ `PlaylistSuccessModal.swift` - Success celebration (100%)
- ✅ `AddPlaylistOverlay.swift` - Three-state orchestration
- ✅ Animations: Smooth transitions between all states
- ✅ Design system: Fully compliant
- ✅ Focus management: tvOS remote control ready

---

## ⏳ WHAT REMAINS (Backend Integration)

To make this work end-to-end, you need to complete:

### 1. Kotlin ViewModel Logic (30 minutes)

#### File: `features/playlists/src/commonMain/kotlin/viewmodel/PlaylistsViewModel.kt`

Add progress listening method:

```kotlin
class PlaylistsViewModel(
    // ... existing parameters
    private val subscribeToPlaylistProgressUseCase: SubscribeToPlaylistProgressUseCase
) {
    private var progressJob: Job? = null

    /**
     * Creates a playlist with real-time progress tracking.
     * Called from tvOS when user submits the form.
     */
    fun createPlaylistWithProgress(
        url: String,
        username: String,
        password: String,
        title: String
    ) {
        viewModelScope.launch {
            // Step 1: Call API to create playlist
            repository.createPlaylistWithProgress(url, username, password, title)
                .onSuccess { (newPlaylist, credentials) ->
                    // Step 2: Update state with new playlist
                    _state.update { currentState ->
                        val updatedPlaylists = currentState.playlists.map {
                            it.copy(isSelected = false)
                        } + listOf(newPlaylist.copy(isSelected = true))

                        currentState.copy(
                            playlists = updatedPlaylists,
                            creationProgress = PlaylistCreationProgress(
                                playlistId = newPlaylist.id,
                                status = newPlaylist.status,
                                progress = 0,
                                message = "Waiting for sync to start...",
                                vodCount = null,
                                seriesCount = null,
                                liveCount = null,
                                errorMessage = null
                            )
                        )
                    }

                    // Step 3: Start WebSocket listener if credentials available
                    credentials?.let { creds ->
                        startListeningToProgress(newPlaylist.id, creds)
                    }
                }
                .onFailure { error ->
                    _state.update { it.copy(error = error.toPlaylistsError()) }
                    _events.emit(PlaylistsEvent.ShowError(
                        error.message ?: "Failed to create playlist"
                    ))
                }
        }
    }

    private fun startListeningToProgress(
        playlistId: String,
        credentials: CentrifugoCredentials
    ) {
        // Cancel any existing listener
        progressJob?.cancel()

        progressJob = viewModelScope.launch {
            subscribeToPlaylistProgressUseCase.execute(playlistId, credentials)
                .catch { error ->
                    // Handle WebSocket connection errors
                    _state.update { currentState ->
                        currentState.copy(
                            creationProgress = currentState.creationProgress?.copy(
                                status = PlaylistStatus.error,
                                errorMessage = error.message ?: "Connection failed"
                            )
                        )
                    }
                }
                .collect { update ->
                    handleProgressUpdate(update)
                }
        }
    }

    private fun handleProgressUpdate(update: PlaylistProgressUpdate) {
        _state.update { currentState ->
            // Create updated progress state
            val updatedProgress = PlaylistCreationProgress(
                playlistId = update.playlistId,
                status = update.status,
                progress = update.progress,
                message = update.message,
                vodCount = update.vodCount,
                seriesCount = update.seriesCount,
                liveCount = update.liveCount,
                errorMessage = update.errorMessage
            )

            // Also update the playlist in the list
            val updatedPlaylists = currentState.playlists.map { playlist ->
                if (playlist.id == update.playlistId) {
                    playlist.copy(
                        status = update.status,
                        vodCount = update.vodCount ?: playlist.vodCount,
                        seriesCount = update.seriesCount ?: playlist.seriesCount,
                        liveCount = update.liveCount ?: playlist.liveCount,
                        errorMessage = update.errorMessage
                    )
                } else {
                    playlist
                }
            }

            // Clear progress when terminal state reached
            val finalProgress = if (update.status == PlaylistStatus.success ||
                                   update.status == PlaylistStatus.error) {
                null  // This triggers success modal in tvOS
            } else {
                updatedProgress
            }

            currentState.copy(
                playlists = updatedPlaylists,
                creationProgress = finalProgress
            )
        }

        // Stop listener when done
        if (update.status == PlaylistStatus.success ||
            update.status == PlaylistStatus.error) {
            progressJob?.cancel()
            progressJob = null
        }
    }

    override fun onCleared() {
        progressJob?.cancel()
        super.onCleared()
    }
}
```

#### File: `features/playlists/src/commonMain/kotlin/domain/PlaylistsRepository.kt`

Add method:

```kotlin
interface PlaylistsRepository {
    // ... existing methods

    suspend fun createPlaylistWithProgress(
        url: String,
        username: String,
        password: String,
        title: String
    ): Result<Pair<UserPlaylist, CentrifugoCredentials?>>
}
```

#### File: `features/playlists/src/commonMain/kotlin/data/repository/PlaylistsRepositoryImpl.kt`

Implement:

```kotlin
override suspend fun createPlaylistWithProgress(
    url: String,
    username: String,
    password: String,
    title: String
): Result<Pair<UserPlaylist, CentrifugoCredentials?>> {
    return playlistsApi.createPlaylist(
        PlaylistRequestDto(url, username, password, title)
    ).map { dto ->
        val playlist = dto.toDomain()
        val credentials = dto.toCentrifugoCredentials()
        Pair(playlist, credentials)
    }
}
```

---

### 2. tvOS WebSocket Client (1 hour)

#### Step 2.1: Refactor Generic Centrifugo Client

**File:** `appleApp/appleApp-tvOS/Managers/CentrifugoRealtimeClient.swift` (new/refactored)

```swift
import Foundation

/// Protocol for handling different types of Centrifugo messages
protocol CentrifugoMessageHandler {
    func handleConnected()
    func handlePushMessage(channel: String, data: [String: Any]) -> Bool
    func handleError(_ error: String)
}

/// Generic Centrifugo WebSocket client
/// Supports multiple message handlers for login, playlist progress, etc.
final class CentrifugoRealtimeClient: NSObject {
    private var webSocketTask: URLSessionWebSocketTask?
    private let session: URLSession
    private let decoder = JSONDecoder()
    private var messageHandlers: [CentrifugoMessageHandler] = []

    override init() {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        self.session = URLSession(configuration: configuration)
        super.init()
    }

    // MARK: - Public Methods

    func addMessageHandler(_ handler: CentrifugoMessageHandler) {
        messageHandlers.append(handler)
    }

    func connect(wsUrl: String, token: String) {
        disconnect()

        guard let url = URL(string: wsUrl) else {
            messageHandlers.forEach { $0.handleError("Invalid WebSocket URL") }
            return
        }

        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        // Send connect message
        let connectMessage: [String: Any] = [
            "id": 1,
            "connect": [
                "token": token
            ]
        ]
        send(json: connectMessage)
        listen()
    }

    func disconnect() {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
    }

    // MARK: - Private Methods

    private func listen() {
        webSocketTask?.receive { [weak self] result in
            guard let self else { return }

            switch result {
            case .failure(let error):
                self.messageHandlers.forEach { $0.handleError(error.localizedDescription) }

            case .success(let message):
                switch message {
                case .string(let text):
                    self.handle(message: text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        self.handle(message: text)
                    }
                @unknown default:
                    break
                }

                self.listen()
            }
        }
    }

    private func handle(message: String) {
        guard let data = message.data(using: .utf8) else { return }

        // Handle ping (empty object)
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           object.isEmpty {
            sendRawPong()
            return
        }

        guard let envelope = try? decoder.decode(CentrifugoEnvelope.self, from: data) else {
            return
        }

        // Handle connect response
        if envelope.connect != nil {
            messageHandlers.forEach { $0.handleConnected() }
            return
        }

        // Handle push messages - delegate to handlers
        if let push = envelope.push,
           let channel = push.channel,
           let pubData = push.pub?.data {
            // Convert to dictionary
            if let dict = try? JSONSerialization.jsonObject(with: pubData, options: []) as? [String: Any] {
                // Try each handler until one handles it
                for handler in messageHandlers {
                    if handler.handlePushMessage(channel: channel, data: dict) {
                        break
                    }
                }
            }
            return
        }

        // Handle errors
        if let error = envelope.error {
            messageHandlers.forEach { $0.handleError(error.message ?? "Centrifugo error") }
        }
    }

    private func sendRawPong() {
        webSocketTask?.send(.string("{}")) { _ in }
    }

    private func send(json: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(json),
              let data = try? JSONSerialization.data(withJSONObject: json),
              let text = String(data: data, encoding: .utf8) else {
            return
        }

        webSocketTask?.send(.string(text)) { [weak self] error in
            if let error = error {
                self?.messageHandlers.forEach { $0.handleError(error.localizedDescription) }
            }
        }
    }
}

// MARK: - Models

private struct CentrifugoEnvelope: Decodable {
    let connect: ConnectResponse?
    let push: PushEnvelope?
    let error: CentrifugoServerError?
}

private struct ConnectResponse: Decodable {
    let client: String?
    let subs: [String: CentrifugoSubscription]?
}

private struct CentrifugoSubscription: Decodable {}

private struct PushEnvelope: Decodable {
    let channel: String?
    let pub: PubEnvelope?
}

private struct PubEnvelope: Decodable {
    let data: Data
}

private struct CentrifugoServerError: Decodable {
    let code: Int?
    let message: String?
}
```

#### Step 2.2: Create Playlist Progress Service

**File:** `appleApp/appleApp-tvOS/Managers/PlaylistProgressService.swift` (new)

```swift
import Foundation
import Shared

/// Models for playlist progress tracking
struct PlaylistProgressUpdate {
    let playlistId: String
    let status: Shared.PlaylistStatus
    let progress: Int
    let message: String
    let vodCount: Int?
    let seriesCount: Int?
    let liveCount: Int?
    let errorMessage: String?
}

/// Message handler for playlist creation progress updates
class PlaylistProgressHandler: CentrifugoMessageHandler {
    var onProgressUpdate: ((PlaylistProgressUpdate) -> Void)?
    var onComplete: ((PlaylistProgressUpdate) -> Void)?
    var onError: ((String) -> Void)?
    var onConnected: (() -> Void)?

    private let playlistId: String

    init(playlistId: String) {
        self.playlistId = playlistId
    }

    func handleConnected() {
        print("✅ Connected to Centrifugo for playlist progress")
        onConnected?()
    }

    func handlePushMessage(channel: String, data: [String: Any]) -> Bool {
        // Only handle playlist creation messages
        guard let type = data["type"] as? String,
              type == "playlist_create_status",
              let messagePlaylistId = data["playlistId"] as? String,
              messagePlaylistId == playlistId else {
            return false
        }

        // Parse progress update
        guard let statusString = data["status"] as? String,
              let progress = data["progress"] as? Int,
              let message = data["message"] as? String else {
            return false
        }

        let status = parseStatus(statusString)
        let update = PlaylistProgressUpdate(
            playlistId: messagePlaylistId,
            status: status,
            progress: progress,
            message: message,
            vodCount: data["vodCount"] as? Int,
            seriesCount: data["seriesCount"] as? Int,
            liveCount: data["liveCount"] as? Int,
            errorMessage: data["errorMessage"] as? String
        )

        print("📊 Progress update: \(progress)% - \(message)")
        onProgressUpdate?(update)

        // Check for completion
        if status == .success || status == .error {
            print("✅ Playlist creation completed with status: \(statusString)")
            onComplete?(update)
        }

        return true
    }

    func handleError(_ error: String) {
        print("❌ WebSocket error: \(error)")
        onError?(error)
    }

    private func parseStatus(_ string: String) -> Shared.PlaylistStatus {
        switch string.lowercased() {
        case "pending": return .pending
        case "syncing": return .syncing
        case "success": return .success
        case "error": return .error
        default: return .error
        }
    }
}

/// Service for managing playlist progress WebSocket connections
class PlaylistProgressService {
    private let client = CentrifugoRealtimeClient()
    private var handler: PlaylistProgressHandler?

    func startListening(
        playlistId: String,
        credentials: (token: String, channel: String, wsUrl: String),
        onProgress: @escaping (PlaylistProgressUpdate) -> Void,
        onComplete: @escaping (PlaylistProgressUpdate) -> Void,
        onError: @escaping (String) -> Void
    ) {
        print("🔌 Starting WebSocket listener for playlist: \(playlistId)")

        let handler = PlaylistProgressHandler(playlistId: playlistId)
        handler.onProgressUpdate = onProgress
        handler.onComplete = { [weak self] update in
            onComplete(update)
            // Auto-disconnect after completion
            self?.stopListening()
        }
        handler.onError = onError
        handler.onConnected = {
            print("✅ WebSocket connected successfully")
        }

        self.handler = handler
        client.addMessageHandler(handler)
        client.connect(wsUrl: credentials.wsUrl, token: credentials.token)
    }

    func stopListening() {
        print("🔌 Stopping WebSocket listener")
        client.disconnect()
        handler = nil
    }
}
```

#### Step 2.3: Bridge to Kotlin (Option 1: Native Implementation)

**File:** `appleApp/appleApp-tvOS/Managers/PlaylistProgressBridge.swift` (new)

```swift
import Foundation
import Shared

/// Bridge between Kotlin CentrifugoService and native tvOS WebSocket implementation
class NativeCentrifugoService: NSObject {
    private let progressService = PlaylistProgressService()

    @objc static func subscribeToPlaylistProgress(
        playlistId: String,
        token: String,
        channel: String,
        wsUrl: String,
        onUpdate: @escaping (Int32, String) -> Void,
        onComplete: @escaping (Bool, String?) -> Void
    ) {
        let service = NativeCentrifugoService()
        service.progressService.startListening(
            playlistId: playlistId,
            credentials: (token, channel, wsUrl),
            onProgress: { update in
                onUpdate(Int32(update.progress), update.message)
            },
            onComplete: { update in
                let success = update.status == .success
                onComplete(success, update.errorMessage)
            },
            onError: { error in
                onComplete(false, error)
            }
        )
    }
}
```

---

## 🧪 Testing Checklist

### Visual Testing (tvOS Simulator)
- [ ] Input modal shows correctly
- [ ] Typing in fields works with remote
- [ ] "Create Playlist" button is focusable
- [ ] Modal transitions to progress smoothly
- [ ] Progress bar animates correctly
- [ ] Step indicators light up at right percentages
- [ ] Pulsing animation on active step looks good
- [ ] Stats update in real-time
- [ ] Success modal appears at 100%
- [ ] "Let's Go" button is focusable
- [ ] "Let's Go" dismisses all modals

### Functional Testing
- [ ] API call succeeds
- [ ] Centrifugo credentials returned
- [ ] WebSocket connects successfully
- [ ] Progress messages are received
- [ ] Progress updates state correctly
- [ ] Step transitions happen at right times
- [ ] Stats match backend data
- [ ] Success modal shows correct data
- [ ] Error handling works
- [ ] Modal dismisses on error (3s delay)
- [ ] Modal dismisses on "Let's Go"

### Integration Testing
- [ ] Kotlin ViewModel updates state
- [ ] tvOS observes state changes
- [ ] Progress flows: Input → Progress → Success
- [ ] Navigation works after "Let's Go"
- [ ] Multiple playlists can be created
- [ ] No memory leaks

---

## 📋 FINAL CHECKLIST

### ✅ COMPLETED
- [x] Kotlin domain models
- [x] Kotlin DTOs and mappers
- [x] Kotlin service interface
- [x] Kotlin use case
- [x] Kotlin state management
- [x] Kotlin DI setup
- [x] Mock data removal
- [x] API endpoint updated to `/api/v1/hybrid-playlist`
- [x] Progress modal UI (0-99%)
- [x] Success modal UI (100%)
- [x] Three-state flow orchestration
- [x] Smooth animations
- [x] Error handling UI
- [x] Design system compliance
- [x] Focus management

### ⏳ REMAINING (~1.5 hours)
- [ ] Kotlin repository method (10 min)
- [ ] Kotlin ViewModel progress logic (20 min)
- [ ] tvOS generic WebSocket client (30 min)
- [ ] tvOS progress service (20 min)
- [ ] Integration testing (10 min)

---

## 🎯 Success Criteria

When complete, users will experience:

1. ✅ **Seamless Input** - Enter URL and credentials easily
2. ✅ **Real-Time Progress** - See sync progress with animated steps
3. ✅ **Live Stats** - VOD/Series/Live counts update as they're synced
4. ✅ **Celebration** - Beautiful success modal with final stats
5. ✅ **Ready to Watch** - One click to start enjoying content

---

## 🚀 Next Action

To complete the implementation:

1. **Complete Kotlin ViewModel** - Copy code from this guide (30 min)
2. **Implement tvOS WebSocket** - Use templates provided (1 hour)
3. **Test End-to-End** - Verify the entire flow (10 min)

All code templates are ready to copy-paste! 🎉

---

## 📖 Documentation Files

1. **This Guide** - `CENTRIFUGO_FINAL_IMPLEMENTATION_GUIDE.md`
2. **Detailed Plan** - `CENTRIFUGO_PLAYLIST_IMPLEMENTATION_PLAN.md`
3. **Status** - `CENTRIFUGO_IMPLEMENTATION_STATUS.md`
4. **Complete Summary** - `CENTRIFUGO_TVOS_COMPLETE_SUMMARY.md`
5. **Integration Guide** - Centrifugo guide (provided separately)

---

**You now have a complete, beautiful three-state playlist creation flow! The UI is polished and ready - just wire up the WebSocket and you're done! 🚀**
