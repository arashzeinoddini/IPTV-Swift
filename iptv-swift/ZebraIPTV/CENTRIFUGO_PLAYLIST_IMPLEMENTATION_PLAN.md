# Centrifugo Real-Time Playlist Creation Progress: Implementation Plan

## Executive Summary

This document provides a comprehensive, step-by-step implementation plan to integrate Centrifugo WebSocket real-time progress tracking for playlist creation in the ZebraIPTV app. The plan follows Clean Architecture principles, matches existing patterns in the home feature, and adheres to all coding standards defined in `docs/CODING_STANDARDS.md`.

---

## Table of Contents

1. [Current Architecture Analysis](#1-current-architecture-analysis)
2. [Missing Pieces](#2-missing-pieces)
3. [Implementation Strategy](#3-implementation-strategy)
4. [Detailed Implementation Steps](#4-detailed-implementation-steps)
5. [Code Examples](#5-code-examples)
6. [Testing Strategy](#6-testing-strategy)
7. [Integration Checklist](#7-integration-checklist)

---

## 1. Current Architecture Analysis

### What We Have ✅

#### iOS Side (Swift)
- **`CentrifugoRealtimeClient`** (`CentrifugoLoginService.swift:251-369`)
  - Generic WebSocket client using `URLSessionWebSocketTask`
  - Handles: connect, ping/pong, push messages, error handling
  - Currently hardcoded for login flow only (`login_success` message type)
  - Pattern: Callback-based with `onConnected`, `onLoginSuccess`, `onError`

- **`CentrifugoLoginService`** (`CentrifugoLoginService.swift:75-169`)
  - REST API client for `POST /api/v1/auth/login-or-register`
  - Returns `LoginSessionData` with Centrifugo credentials
  - Pattern matches what we need for playlist creation

- **`PlaylistsViewModelWrapper`** (`PlaylistsViewModelWrapper.swift:1-410`)
  - Observes Kotlin `PlaylistsViewModel` state via `StateFlow`
  - Manages playlist creation locally (no backend integration yet)
  - Syncs with `PlaylistManager` (UserDefaults persistence)

#### Kotlin/KMM Side (Shared)
- **Clean Architecture Layers:**
  ```
  Domain Layer:    PlaylistsRepository, CreatePlaylistUseCase
  Data Layer:      PlaylistsApi, PlaylistsApiImpl, PlaylistDto
  Presentation:    PlaylistsViewModel, PlaylistsState, PlaylistsEvent
  ```

- **Playlist Creation API:**
  - `POST /api/v1/playlist` endpoint exists
  - Request: `PlaylistRequestDto(url, username, password, title)`
  - Response: `PlaylistDto` (but missing Centrifugo fields!)

- **State Management:**
  - Immutable state pattern using `StateFlow`
  - Event emission via `SharedFlow`
  - Following home feature patterns

### What's Missing ❌

#### Backend API Response (Critical!)
The current `POST /api/v1/playlist` endpoint returns:
```json
{
  "id": "...",
  "userId": "...",
  "status": "pending",
  ...
}
```

But the Centrifugo integration guide says it should return:
```json
{
  "id": "...",
  "userId": "...",
  "status": "pending",
  "centrifugoToken": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "centrifugoChannel": "playlist-create:550e8400-e29b-41d4-a716-446655440000",
  "centrifugoWsUrl": "wss://staging.zebraiptv.com/centrifugo/connection/websocket",
  ...
}
```

**ACTION REQUIRED:** Backend team must update the playlist creation endpoint!

#### iOS Side
1. No playlist-specific Centrifugo client
2. No progress tracking models
3. No WebSocket connection management for playlists
4. No UI for showing progress bar/status

#### Kotlin/KMM Side
1. No Centrifugo fields in `PlaylistDto`
2. No WebSocket service abstraction
3. No progress update models
4. No progress listening use case
5. No integration with DI (Koin)

---

## 2. Missing Pieces Breakdown

### Layer-by-Layer Analysis

#### DOMAIN LAYER (Kotlin Shared)
**Missing:**
- `PlaylistProgressUpdate.kt` - Domain model for progress events
- `SubscribeToPlaylistProgressUseCase.kt` - Use case for listening to updates
- Extension to `PlaylistsRepository` interface with progress methods

#### DATA LAYER (Kotlin Shared)
**Missing:**
- `CentrifugoService.kt` - Interface for WebSocket communication
- `CentrifugoServiceImpl.kt` - Implementation (could use Ktor WebSockets)
- `PlaylistProgressUpdateDto.kt` - DTO for incoming WebSocket messages
- Mapper: `PlaylistProgressUpdateDto.toDomain()`
- Update `PlaylistDto` to include Centrifugo credentials

#### PRESENTATION LAYER (Kotlin Shared)
**Missing:**
- Extend `PlaylistsState` with progress tracking fields:
  ```kotlin
  val creationProgress: PlaylistCreationProgress? = null
  ```
- Add `PlaylistsViewModel` methods:
  - `startListeningToProgress(playlistId, credentials)`
  - `stopListeningToProgress()`

#### iOS PRESENTATION LAYER (Swift)
**Missing:**
- `CentrifugoPlaylistProgressClient.swift` - Specialized client for playlist progress
- OR: Refactor `CentrifugoRealtimeClient` to be generic
- Progress UI components (progress bar, status text, counts)
- Integration in `AddPlaylistModal` or dedicated progress screen

---

## 3. Implementation Strategy

### Approach 1: Reuse Existing Client (Recommended) ⭐

**Rationale:**
- `CentrifugoRealtimeClient` already handles all WebSocket mechanics
- Only needs to be made generic for different message types
- Reduces code duplication
- Consistent patterns across login and playlist features

**Steps:**
1. Refactor `CentrifugoRealtimeClient` to be generic
2. Create protocol for handling different message types
3. Implement `PlaylistProgressHandler` conforming to protocol
4. Add to Swift side first, then mirror to Kotlin if needed

### Approach 2: Separate Client (Alternative)

**Rationale:**
- Complete separation of concerns
- Easier to understand each client in isolation
- No risk of breaking existing login flow

**Steps:**
1. Create new `CentrifugoPlaylistProgressClient` as a copy
2. Customize for playlist progress messages
3. Maintain separate from login client

### Recommended: Approach 1

We'll make the client generic to avoid duplication while keeping clear separation through protocols.

---

## 4. Detailed Implementation Steps

### Phase 1: Backend API Contract (MUST DO FIRST!)

**Prerequisite:** Coordinate with backend team!

**Expected Response:**
```json
{
  "status": 200,
  "success": true,
  "message": "Playlist created successfully",
  "results": {
    "data": {
      "id": "550e8400-e29b-41d4-a716-446655440000",
      "userId": "123",
      "providerUrl": "http://provider.com:8080",
      "configUsername": "your_username",
      "title": "My IPTV Playlist",
      "status": "pending",
      "isSelected": false,
      "centrifugoToken": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
      "centrifugoChannel": "playlist-create:550e8400-e29b-41d4-a716-446655440000",
      "centrifugoWsUrl": "wss://staging.zebraiptv.com/centrifugo/connection/websocket",
      "vodCount": 0,
      "seriesCount": 0,
      "liveCount": 0,
      "createdAt": "2024-01-01T12:00:00.000Z",
      "updatedAt": "2024-01-01T12:00:00.000Z"
    }
  }
}
```

---

### Phase 2: Kotlin Shared - Domain Layer

#### Step 2.1: Create Progress Update Domain Model

**File:** `features/playlists/src/commonMain/kotlin/domain/PlaylistProgressUpdate.kt`

```kotlin
package ir.zebraiptv.features.playlists.domain

import ir.zebraiptv.models.playlists.PlaylistStatus

/**
 * Domain model representing real-time playlist creation progress updates
 * from Centrifugo WebSocket.
 */
data class PlaylistProgressUpdate(
    val type: String,                     // "playlist_create_status"
    val playlistId: String,
    val status: PlaylistStatus,           // pending, syncing, success, error
    val progress: Int,                    // 0-100
    val message: String,
    val timestamp: String,
    val vodCount: Int? = null,
    val seriesCount: Int? = null,
    val liveCount: Int? = null,
    val totalStored: Int? = null,
    val errorMessage: String? = null
)

/**
 * Connection credentials for Centrifugo WebSocket
 */
data class CentrifugoCredentials(
    val token: String,
    val channel: String,
    val wsUrl: String
)
```

#### Step 2.2: Create Progress Listening Use Case

**File:** `features/playlists/src/commonMain/kotlin/domain/SubscribeToPlaylistProgressUseCase.kt`

```kotlin
package ir.zebraiptv.features.playlists.domain

import kotlinx.coroutines.flow.Flow

/**
 * Use case for subscribing to real-time playlist creation progress updates.
 *
 * Follows single responsibility principle:
 * - Only handles subscription logic
 * - Delegates actual WebSocket handling to service
 */
class SubscribeToPlaylistProgressUseCase(
    private val centrifugoService: CentrifugoService
) {
    /**
     * Subscribe to playlist progress updates.
     *
     * @param playlistId The playlist ID to monitor
     * @param credentials Centrifugo connection credentials from API response
     * @return Flow of progress updates, emits until playlist reaches terminal state
     */
    fun execute(
        playlistId: String,
        credentials: CentrifugoCredentials
    ): Flow<PlaylistProgressUpdate> {
        return centrifugoService.subscribeToPlaylistProgress(playlistId, credentials)
    }
}
```

#### Step 2.3: Extend Repository Interface

**File:** `features/playlists/src/commonMain/kotlin/domain/PlaylistsRepository.kt`

```kotlin
// Add to existing interface:

interface PlaylistsRepository {
    // ... existing methods

    /**
     * Create a new playlist and return Centrifugo credentials for progress tracking
     */
    suspend fun createPlaylistWithProgress(
        url: String,
        username: String,
        password: String,
        title: String
    ): Result<Pair<UserPlaylist, CentrifugoCredentials?>>
}
```

---

### Phase 3: Kotlin Shared - Data Layer

#### Step 3.1: Update PlaylistDto with Centrifugo Fields

**File:** `features/playlists/src/commonMain/kotlin/data/model/PlaylistDto.kt`

```kotlin
// Add to existing PlaylistDto:

@Serializable
data class PlaylistDto(
    // ... existing fields

    @SerialName("centrifugoToken")
    val centrifugoToken: String? = null,

    @SerialName("centrifugoChannel")
    val centrifugoChannel: String? = null,

    @SerialName("centrifugoWsUrl")
    val centrifugoWsUrl: String? = null
)

// Add mapper for credentials
fun PlaylistDto.toCentrifugoCredentials(): CentrifugoCredentials? {
    return if (centrifugoToken != null && centrifugoChannel != null && centrifugoWsUrl != null) {
        CentrifugoCredentials(
            token = centrifugoToken,
            channel = centrifugoChannel,
            wsUrl = centrifugoWsUrl
        )
    } else {
        null
    }
}
```

#### Step 3.2: Create Progress Update DTO

**File:** `features/playlists/src/commonMain/kotlin/data/model/PlaylistProgressUpdateDto.kt`

```kotlin
package ir.zebraiptv.features.playlists.data.model

import ir.zebraiptv.features.playlists.domain.PlaylistProgressUpdate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class PlaylistProgressUpdateDto(
    @SerialName("type")
    val type: String,

    @SerialName("playlistId")
    val playlistId: String,

    @SerialName("status")
    val status: PlaylistStatusDto,

    @SerialName("progress")
    val progress: Int,

    @SerialName("message")
    val message: String,

    @SerialName("timestamp")
    val timestamp: String,

    @SerialName("vodCount")
    val vodCount: Int? = null,

    @SerialName("seriesCount")
    val seriesCount: Int? = null,

    @SerialName("liveCount")
    val liveCount: Int? = null,

    @SerialName("totalStored")
    val totalStored: Int? = null,

    @SerialName("errorMessage")
    val errorMessage: String? = null
)

fun PlaylistProgressUpdateDto.toDomain(): PlaylistProgressUpdate {
    return PlaylistProgressUpdate(
        type = type,
        playlistId = playlistId,
        status = status.toDomain(),
        progress = progress,
        message = message,
        timestamp = timestamp,
        vodCount = vodCount,
        seriesCount = seriesCount,
        liveCount = liveCount,
        totalStored = totalStored,
        errorMessage = errorMessage
    )
}
```

#### Step 3.3: Create Centrifugo Service Interface

**File:** `features/playlists/src/commonMain/kotlin/data/service/CentrifugoService.kt`

```kotlin
package ir.zebraiptv.features.playlists.data.service

import ir.zebraiptv.features.playlists.domain.CentrifugoCredentials
import ir.zebraiptv.features.playlists.domain.PlaylistProgressUpdate
import kotlinx.coroutines.flow.Flow

/**
 * Service interface for Centrifugo WebSocket communication.
 *
 * Abstraction allows for:
 * - Testing with mock implementations
 * - Platform-specific implementations (iOS native, Kotlin Ktor)
 * - Switching WebSocket libraries without affecting domain
 */
interface CentrifugoService {
    /**
     * Subscribe to playlist creation progress updates via WebSocket.
     *
     * Flow lifecycle:
     * - Connects to Centrifugo on collection
     * - Emits progress updates as they arrive
     * - Completes when playlist reaches terminal state (success/error)
     * - Cancels WebSocket connection when Flow is cancelled
     *
     * @param playlistId The playlist to monitor
     * @param credentials Connection credentials from API
     * @return Flow of progress updates
     */
    fun subscribeToPlaylistProgress(
        playlistId: String,
        credentials: CentrifugoCredentials
    ): Flow<PlaylistProgressUpdate>
}
```

#### Step 3.4: DECISION POINT - Implementation Strategy

**Option A: Platform-Specific Implementation (Recommended for iOS-first)**

Create the implementation in **Swift** first:
- Reuse existing `CentrifugoRealtimeClient`
- Bridge to Kotlin via expect/actual pattern or callback
- Faster to implement, leverages existing tested code

**Option B: Kotlin Implementation with Ktor WebSockets**

Create implementation in Kotlin shared code:
- Uses Ktor WebSocket client
- Works on all platforms automatically
- More complex, needs new dependencies

**Recommendation: Option A (iOS-first, then migrate)**

For now, we'll implement in Swift and bridge back to Kotlin. Later, we can create a Kotlin implementation if needed.

#### Step 3.5: Update Repository Implementation

**File:** `features/playlists/src/commonMain/kotlin/data/repository/PlaylistsRepositoryImpl.kt`

```kotlin
// Add method to existing class:

override suspend fun createPlaylistWithProgress(
    url: String,
    username: String,
    password: String,
    title: String
): Result<Pair<UserPlaylist, CentrifugoCredentials?>> {
    return playlistsApi.createPlaylist(
        PlaylistRequestDto(
            url = url,
            username = username,
            password = password,
            title = title
        )
    ).map { dto ->
        val playlist = dto.toDomain()
        val credentials = dto.toCentrifugoCredentials()
        Pair(playlist, credentials)
    }
}
```

---

### Phase 4: Kotlin Shared - Presentation Layer

#### Step 4.1: Extend PlaylistsState

**File:** `features/playlists/src/commonMain/kotlin/viewmodel/PlaylistsState.kt`

```kotlin
// Add to existing data class:

data class PlaylistsState(
    // ... existing fields

    /**
     * Current playlist creation progress, if any.
     * Null when no playlist is being created.
     */
    val creationProgress: PlaylistCreationProgress? = null
) {
    companion object {
        fun initial() = PlaylistsState(
            isLoading = false,
            isLoadingMore = false,
            playlists = emptyList(),
            error = null,
            hasMore = false,
            nextPageUrl = null,
            remainingItemsCount = 0,
            creationProgress = null
        )
    }
}

/**
 * Represents the state of playlist creation in progress
 */
data class PlaylistCreationProgress(
    val playlistId: String,
    val status: PlaylistStatus,
    val progress: Int,            // 0-100
    val message: String,
    val vodCount: Int? = null,
    val seriesCount: Int? = null,
    val liveCount: Int? = null,
    val errorMessage: String? = null
)
```

#### Step 4.2: Update PlaylistsViewModel

**File:** `features/playlists/src/commonMain/kotlin/viewmodel/PlaylistsViewModel.kt`

```kotlin
// Add to existing class:

class PlaylistsViewModel(
    // ... existing dependencies
    private val subscribeToPlaylistProgressUseCase: SubscribeToPlaylistProgressUseCase
) {
    // ... existing code

    private var progressJob: Job? = null

    /**
     * Creates a playlist and starts listening to progress updates.
     *
     * Flow:
     * 1. Call API to create playlist (returns with Centrifugo credentials)
     * 2. Update state with new playlist
     * 3. If credentials present, start WebSocket listener
     * 4. Update state as progress events arrive
     * 5. Complete when terminal state reached
     */
    fun createPlaylistWithProgress(
        url: String,
        username: String,
        password: String,
        title: String
    ) {
        viewModelScope.launch {
            // Step 1: Create playlist via API
            repository.createPlaylistWithProgress(url, username, password, title)
                .onSuccess { (newPlaylist, credentials) ->
                    // Step 2: Update state with new playlist
                    _state.update { currentState ->
                        // Deselect all, select new one
                        val updatedPlaylists = currentState.playlists.map {
                            it.copy(isSelected = false)
                        } + listOf(newPlaylist.copy(isSelected = true))

                        currentState.copy(
                            playlists = updatedPlaylists,
                            creationProgress = PlaylistCreationProgress(
                                playlistId = newPlaylist.id,
                                status = newPlaylist.status,
                                progress = 0,
                                message = "Waiting for sync to start..."
                            )
                        )
                    }

                    // Step 3: Start listening if credentials available
                    credentials?.let { creds ->
                        startListeningToProgress(newPlaylist.id, creds)
                    }
                }
                .onFailure { error ->
                    _state.update { it.copy(error = error.toPlaylistsError()) }
                    _events.emit(PlaylistsEvent.ShowError(error.message ?: "Failed to create playlist"))
                }
        }
    }

    /**
     * Subscribes to playlist creation progress via WebSocket.
     * Updates state as events arrive.
     */
    private fun startListeningToProgress(
        playlistId: String,
        credentials: CentrifugoCredentials
    ) {
        // Cancel any existing progress listener
        progressJob?.cancel()

        progressJob = viewModelScope.launch {
            subscribeToPlaylistProgressUseCase.execute(playlistId, credentials)
                .catch { error ->
                    // Handle WebSocket errors
                    _state.update { currentState ->
                        currentState.copy(
                            creationProgress = currentState.creationProgress?.copy(
                                status = PlaylistStatus.error,
                                errorMessage = error.message ?: "Connection failed"
                            )
                        )
                    }
                }
                .collect { progressUpdate ->
                    handleProgressUpdate(progressUpdate)
                }
        }
    }

    private fun handleProgressUpdate(update: PlaylistProgressUpdate) {
        _state.update { currentState ->
            // Update creation progress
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

            // Clear progress when complete
            val finalProgress = if (update.status == PlaylistStatus.success ||
                                   update.status == PlaylistStatus.error) {
                null
            } else {
                updatedProgress
            }

            currentState.copy(
                playlists = updatedPlaylists,
                creationProgress = finalProgress
            )
        }

        // Cancel listener when done
        if (update.status == PlaylistStatus.success || update.status == PlaylistStatus.error) {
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

#### Step 4.3: Update DI Module

**File:** `features/playlists/src/commonMain/kotlin/di/PlaylistsModule.kt`

```kotlin
// Add to existing module:

val playlistsModule: Module = module {
    // ... existing definitions

    // Centrifugo service (platform-specific implementation)
    single<CentrifugoService> {
        // This will be provided by iOS platform code
        // For now, create a no-op implementation
        NoOpCentrifugoService()
    }

    // Progress use case
    single {
        SubscribeToPlaylistProgressUseCase(
            centrifugoService = get()
        )
    }

    // Update ViewModel factory to inject new use case
    factory {
        PlaylistsViewModel(
            fetchPlaylistsUseCase = get(),
            loadMorePlaylistsUseCase = get(),
            selectPlaylistUseCase = get(),
            selectPlaylistRemoteUseCase = get(),
            createPlaylistUseCase = get(),
            subscribeToPlaylistProgressUseCase = get()
        )
    }
}

// Temporary no-op implementation
class NoOpCentrifugoService : CentrifugoService {
    override fun subscribeToPlaylistProgress(
        playlistId: String,
        credentials: CentrifugoCredentials
    ): Flow<PlaylistProgressUpdate> = emptyFlow()
}
```

---

### Phase 5: iOS Implementation

#### Step 5.1: Refactor CentrifugoRealtimeClient to be Generic

**File:** `appleApp/appleApp-tvOS/Managers/CentrifugoRealtimeClient.swift` (new file)

```swift
import Foundation

/// Protocol for handling different types of Centrifugo messages
protocol CentrifugoMessageHandler {
    /// Called when successfully connected to Centrifugo
    func handleConnected()

    /// Called when a push message is received
    /// Return true if message was handled, false to continue to next handler
    func handlePushMessage(channel: String, data: [String: Any]) -> Bool

    /// Called when an error occurs
    func handleError(_ error: String)
}

/// Generic Centrifugo WebSocket client
/// Reusable across login, playlist progress, and future features
final class CentrifugoRealtimeClient: NSObject {
    // MARK: - Properties

    private var webSocketTask: URLSessionWebSocketTask?
    private let session: URLSession
    private let decoder = JSONDecoder()
    private var messageHandlers: [CentrifugoMessageHandler] = []

    // MARK: - Initialization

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

        // Handle push messages
        if let push = envelope.push,
           let channel = push.channel,
           let pubData = push.pub?.rawData {
            // Try each handler until one handles it
            for handler in messageHandlers {
                if handler.handlePushMessage(channel: channel, data: pubData) {
                    break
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
    let rawData: [String: Any]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let nestedContainer = try container.nestedContainer(keyedBy: DynamicKey.self, forKey: .data)
        var dict: [String: Any] = [:]

        for key in nestedContainer.allKeys {
            if let stringValue = try? nestedContainer.decode(String.self, forKey: key) {
                dict[key.stringValue] = stringValue
            } else if let intValue = try? nestedContainer.decode(Int.self, forKey: key) {
                dict[key.stringValue] = intValue
            } else if let boolValue = try? nestedContainer.decode(Bool.self, forKey: key) {
                dict[key.stringValue] = boolValue
            }
        }
        self.rawData = dict
    }

    enum CodingKeys: String, CodingKey {
        case data
    }

    struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int?

        init?(stringValue: String) {
            self.stringValue = stringValue
            self.intValue = nil
        }

        init?(intValue: Int) {
            self.stringValue = "\(intValue)"
            self.intValue = intValue
        }
    }
}

private struct CentrifugoServerError: Decodable {
    let code: Int?
    let message: String?
}
```

#### Step 5.2: Create Playlist Progress Handler

**File:** `appleApp/appleApp-tvOS/Managers/PlaylistProgressService.swift` (new file)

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

        onProgressUpdate?(update)

        // Check for completion
        if status == .success || status == .error {
            onComplete?(update)
        }

        return true
    }

    func handleError(_ error: String) {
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
        let handler = PlaylistProgressHandler(playlistId: playlistId)
        handler.onProgressUpdate = onProgress
        handler.onComplete = { [weak self] update in
            onComplete(update)
            self?.stopListening()
        }
        handler.onError = onError
        handler.onConnected = {
            print("✅ Connected to Centrifugo for playlist progress")
        }

        self.handler = handler
        client.addMessageHandler(handler)
        client.connect(wsUrl: credentials.wsUrl, token: credentials.token)
    }

    func stopListening() {
        client.disconnect()
        handler = nil
    }
}
```

#### Step 5.3: Integrate with PlaylistsViewModelWrapper

**File:** `appleApp/appleApp-tvOS/ViewModels/PlaylistsViewModelWrapper.swift`

```swift
// Add to existing class:

private let progressService = PlaylistProgressService()

// Replace createPlaylist method with:

func createPlaylist(title: String?, url: String, username: String, password: String) {
    guard let kotlinViewModel else { return }

    // Call Kotlin side which will:
    // 1. Make API call to create playlist
    // 2. Return with Centrifugo credentials
    // 3. Update state with new playlist
    // 4. Start WebSocket listener internally

    PlaylistsViewModelBridgeKt.createPlaylistWithProgress(
        viewModel: kotlinViewModel,
        title: title,
        url: url,
        username: username,
        password: password
    )

    // Note: Progress updates will come through state flow automatically
    // No need for separate Swift-side WebSocket (Kotlin handles it)
}

// OR if you want Swift-side control:

func createPlaylistWithProgress(title: String?, url: String, username: String, password: String) {
    Task {
        do {
            // Call backend API
            let service = try CentrifugoLoginService(baseURL: DIHelper.shared.baseUrl())
            // ... make API call to POST /api/v1/hybrid-playlist
            // ... get response with playlist + credentials

            if let credentials = response.centrifugoCredentials {
                startProgressListener(
                    playlistId: response.playlist.id,
                    credentials: credentials
                )
            }
        } catch {
            print("❌ Failed to create playlist: \(error)")
        }
    }
}

private func startProgressListener(
    playlistId: String,
    credentials: (token: String, channel: String, wsUrl: String)
) {
    progressService.startListening(
        playlistId: playlistId,
        credentials: credentials,
        onProgress: { [weak self] update in
            Task { @MainActor in
                self?.updateProgress(update)
            }
        },
        onComplete: { [weak self] update in
            Task { @MainActor in
                self?.handleProgressComplete(update)
            }
        },
        onError: { error in
            print("❌ Progress error: \(error)")
        }
    )
}

private func updateProgress(_ update: PlaylistProgressUpdate) {
    // Update local state or let Kotlin state flow handle it
    print("📊 Progress: \(update.progress)% - \(update.message)")
}

private func handleProgressComplete(_ update: PlaylistProgressUpdate) {
    print("✅ Playlist creation complete")
    progressService.stopListening()
}
```

#### Step 5.4: Create Progress UI Component

**File:** `appleApp/appleApp-tvOS/Views/Playlists/Components/PlaylistCreationProgressView.swift` (new file)

```swift
import SwiftUI
import Shared

struct PlaylistCreationProgressView: View {
    let progress: Shared.PlaylistCreationProgress

    var body: some View {
        VStack(spacing: CGFloat(Shared.Spacing.shared.large)) {
            // Status header
            HStack {
                ProgressView()
                    .scaleEffect(1.5)

                Text(progress.message)
                    .zebraiptvTypography(.bodyLarge)
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
            }

            // Progress bar
            VStack(spacing: CGFloat(Shared.Spacing.shared.small)) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        // Background
                        Rectangle()
                            .fill(ZebraIPTVTheme.Colors.surfaceVariant)
                            .frame(height: 8)
                            .cornerRadius(4)

                        // Fill
                        Rectangle()
                            .fill(ZebraIPTVTheme.Colors.primary)
                            .frame(width: geometry.size.width * CGFloat(progress.progress) / 100, height: 8)
                            .cornerRadius(4)
                            .animation(.easeInOut, value: progress.progress)
                    }
                }
                .frame(height: 8)

                Text("\(progress.progress)%")
                    .zebraiptvTypography(.bodyMedium)
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
            }

            // Stats (if available)
            if let vodCount = progress.vodCount,
               let seriesCount = progress.seriesCount,
               let liveCount = progress.liveCount {
                HStack(spacing: CGFloat(Shared.Spacing.shared.xLarge)) {
                    statView(label: "VOD", count: vodCount)
                    statView(label: "Series", count: seriesCount)
                    statView(label: "Live", count: liveCount)
                }
            }

            // Error message (if failed)
            if progress.status == .error, let errorMessage = progress.errorMessage {
                Text(errorMessage)
                    .zebraiptvTypography(.bodyMedium)
                    .foregroundColor(ZebraIPTVTheme.Colors.error)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(CGFloat(Shared.Spacing.shared.xLarge))
        .background(ZebraIPTVTheme.Colors.surface)
        .cornerRadius(CGFloat(Shared.CornerRadius.shared.large))
    }

    private func statView(label: String, count: Int) -> some View {
        VStack(spacing: CGFloat(Shared.Spacing.shared.xSmall)) {
            Text("\(count)")
                .zebraiptvTypography(.headlineMedium)
                .foregroundColor(ZebraIPTVTheme.Colors.primary)

            Text(label)
                .zebraiptvTypography(.bodySmall)
                .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
        }
    }
}
```

#### Step 5.5: Integrate Progress UI into AddPlaylistModal

**File:** `appleApp/appleApp-tvOS/Views/Playlists/Components/AddPlaylistModal.swift`

```swift
// Add to existing view:

@EnvironmentObject private var playlistsViewModel: PlaylistsViewModelWrapper

var body: some View {
    VStack {
        if let progress = playlistsViewModel.state.creationProgress {
            // Show progress overlay
            PlaylistCreationProgressView(progress: progress)
                .transition(.scale.combined(with: .opacity))
        } else {
            // Show normal creation form
            existingFormContent
        }
    }
    .animation(.spring(), value: playlistsViewModel.state.creationProgress != nil)
}
```

---

## 5. Code Examples

### Example: Complete Flow

```swift
// 1. User submits playlist creation form
addPlaylistPresenter.submit() // triggers createPlaylist

// 2. API call returns with Centrifugo credentials
// Response:
{
  "id": "abc123",
  "status": "pending",
  "centrifugoToken": "eyJ...",
  "centrifugoChannel": "playlist-create:abc123",
  "centrifugoWsUrl": "wss://staging.zebraiptv.com/centrifugo/connection/websocket"
}

// 3. Kotlin ViewModel starts WebSocket listener
viewModel.createPlaylistWithProgress(...)
  → repository.createPlaylistWithProgress(...)
  → Returns playlist + credentials
  → startListeningToProgress(playlistId, credentials)
  → subscribeToPlaylistProgressUseCase.execute(...)
  → centrifugoService.subscribeToPlaylistProgress(...)
  → Flow emits updates

// 4. Progress updates arrive via WebSocket
{
  "push": {
    "channel": "playlist-create:abc123",
    "pub": {
      "data": {
        "type": "playlist_create_status",
        "playlistId": "abc123",
        "status": "syncing",
        "progress": 75,
        "message": "Streams synchronized: 2300 total",
        "vodCount": 1500,
        "seriesCount": 300,
        "liveCount": 500
      }
    }
  }
}

// 5. ViewModel updates state
_state.update {
  it.copy(
    creationProgress = PlaylistCreationProgress(
      playlistId = "abc123",
      status = .syncing,
      progress = 75,
      message = "Streams synchronized: 2300 total",
      vodCount = 1500,
      seriesCount = 300,
      liveCount = 500
    )
  )
}

// 6. Swift observes state changes
playlistsViewModel.$state
  .sink { state in
    if let progress = state.creationProgress {
      // Update UI
    }
  }

// 7. Completion
{
  "status": "success",
  "progress": 100,
  "message": "Playlist sync completed successfully"
}

// ViewModel clears progress, WebSocket closes
_state.update { it.copy(creationProgress = nil) }
progressJob?.cancel()
```

---

## 6. Testing Strategy

### Unit Tests

#### Kotlin Tests

```kotlin
class SubscribeToPlaylistProgressUseCaseTest {
    @Test
    fun `execute emits progress updates from service`() = runTest {
        val mockService = MockCentrifugoService()
        val useCase = SubscribeToPlaylistProgressUseCase(mockService)

        val credentials = CentrifugoCredentials(
            token = "test-token",
            channel = "playlist-create:123",
            wsUrl = "wss://test.com"
        )

        val updates = useCase.execute("123", credentials).take(3).toList()

        assertEquals(3, updates.size)
        assertEquals(0, updates[0].progress)
        assertEquals(50, updates[1].progress)
        assertEquals(100, updates[2].progress)
    }
}

class PlaylistsViewModelTest {
    @Test
    fun `createPlaylistWithProgress updates state with progress`() = runTest {
        val mockRepo = MockPlaylistsRepository()
        val mockProgressUseCase = MockSubscribeToPlaylistProgressUseCase()
        val viewModel = PlaylistsViewModel(
            // ... inject mocks
            subscribeToPlaylistProgressUseCase = mockProgressUseCase
        )

        viewModel.createPlaylistWithProgress("url", "user", "pass", "title")
        advanceUntilIdle()

        assertNotNull(viewModel.state.value.creationProgress)
        assertEquals("pending", viewModel.state.value.creationProgress?.status)
    }
}
```

#### iOS Tests

```swift
class PlaylistProgressServiceTests: XCTestCase {
    func testProgressUpdatesReceived() {
        let expectation = XCTestExpectation(description: "Progress updates")
        let service = PlaylistProgressService()

        var receivedUpdates: [PlaylistProgressUpdate] = []

        service.startListening(
            playlistId: "test123",
            credentials: (token: "test", channel: "test", wsUrl: "wss://test.com"),
            onProgress: { update in
                receivedUpdates.append(update)
            },
            onComplete: { _ in
                expectation.fulfill()
            },
            onError: { _ in }
        )

        wait(for: [expectation], timeout: 10.0)

        XCTAssertGreaterThan(receivedUpdates.count, 0)
        XCTAssertEqual(receivedUpdates.last?.progress, 100)
    }
}
```

### Integration Tests

1. **Mock Centrifugo Server:**
   - Use test server that simulates Centrifugo protocol
   - Send test progress messages
   - Verify client receives and parses correctly

2. **End-to-End Flow:**
   - Create playlist via test API
   - Connect to test Centrifugo server
   - Verify progress updates received
   - Verify state updates
   - Verify UI updates

---

## 7. Integration Checklist

### Backend (Must be done first!)

- [ ] Update `POST /api/v1/hybrid-playlist` endpoint
- [ ] Return Centrifugo credentials in response
- [ ] Configure Centrifugo server with playlist namespace
- [ ] Test progress message publishing

### Kotlin Shared

- [ ] Create domain models (`PlaylistProgressUpdate`, `CentrifugoCredentials`)
- [ ] Create use case (`SubscribeToPlaylistProgressUseCase`)
- [ ] Create service interface (`CentrifugoService`)
- [ ] Update DTOs (`PlaylistDto` with Centrifugo fields)
- [ ] Update repository (`createPlaylistWithProgress`)
- [ ] Update ViewModel (progress listening logic)
- [ ] Update State (`PlaylistCreationProgress`)
- [ ] Update DI module (inject new dependencies)
- [ ] Write unit tests

### iOS

- [ ] Refactor `CentrifugoRealtimeClient` to be generic
- [ ] Create `PlaylistProgressHandler`
- [ ] Create `PlaylistProgressService`
- [ ] Update `PlaylistsViewModelWrapper` (bridge to Kotlin)
- [ ] Create progress UI component (`PlaylistCreationProgressView`)
- [ ] Integrate into `AddPlaylistModal`
- [ ] Test WebSocket connection
- [ ] Test progress UI updates
- [ ] Test error handling

### Testing

- [ ] Unit tests (Kotlin)
- [ ] Unit tests (Swift)
- [ ] Integration tests
- [ ] Manual testing with staging server
- [ ] Performance testing (memory leaks, etc.)

### Documentation

- [ ] Update API documentation
- [ ] Document WebSocket message format
- [ ] Update architecture diagrams
- [ ] Add troubleshooting guide

---

## 8. Rollout Strategy

### Phase 1: Backend Preparation
- Backend implements endpoint changes
- Deploy to staging environment
- Verify Centrifugo configuration

### Phase 2: Kotlin Implementation
- Implement domain/data layers
- Mock service for testing
- Deploy to staging

### Phase 3: iOS Implementation
- Implement WebSocket client
- Integrate with UI
- Test with mock service

### Phase 4: Integration Testing
- Connect iOS to staging backend
- End-to-end testing
- Performance optimization

### Phase 5: Production Release
- Feature flag (gradual rollout)
- Monitor metrics
- Iterate based on feedback

---

## 9. Potential Issues & Solutions

### Issue 1: Backend Not Ready

**Solution:** Implement mock service in iOS
```swift
class MockPlaylistProgressService: PlaylistProgressService {
    override func startListening(...) {
        // Simulate progress updates locally
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            let progress = min(100, currentProgress + 10)
            onProgress(PlaylistProgressUpdate(...))
            if progress >= 100 {
                timer.invalidate()
                onComplete(PlaylistProgressUpdate(...))
            }
        }
    }
}
```

### Issue 2: WebSocket Connection Failures

**Solutions:**
- Implement exponential backoff retry
- Add connection timeout handling
- Fallback to HTTP polling
- Show user-friendly error messages

### Issue 3: State Synchronization Issues

**Solutions:**
- Single source of truth (Kotlin StateFlow)
- Debounce rapid updates
- Ensure thread-safety (@MainActor in Swift)

### Issue 4: Memory Leaks

**Solutions:**
- Always cancel jobs in `onCleared()`
- Use `[weak self]` in closures
- Properly disconnect WebSocket on completion

---

## 10. Success Criteria

### Functional Requirements
- [ ] Playlist creation returns Centrifugo credentials
- [ ] WebSocket connects successfully
- [ ] Progress updates received and parsed
- [ ] UI updates in real-time
- [ ] Completion detected (success/error)
- [ ] WebSocket closed on completion

### Non-Functional Requirements
- [ ] Connection established < 2 seconds
- [ ] Progress updates received < 500ms latency
- [ ] No memory leaks
- [ ] Graceful error handling
- [ ] Works on poor network conditions

### User Experience
- [ ] Clear progress indication
- [ ] Smooth animations
- [ ] Informative status messages
- [ ] Error messages are actionable

---

## 11. Timeline Estimate

Assuming backend is ready:

| Phase | Tasks | Estimated Time |
|-------|-------|----------------|
| Kotlin Domain | Models, use case, repo interface | 2 hours |
| Kotlin Data | DTOs, service interface, repo impl | 3 hours |
| Kotlin Presentation | ViewModel updates, state changes | 2 hours |
| Kotlin DI | Module updates | 1 hour |
| iOS Client | Refactor generic client | 3 hours |
| iOS Service | Progress handler, service | 2 hours |
| iOS UI | Progress view, integration | 3 hours |
| Testing | Unit + integration tests | 4 hours |
| Documentation | Update docs | 2 hours |
| **Total** | | **22 hours (~3 days)** |

If backend NOT ready, add 1-2 days for mock service development.

---

## 12. Next Steps

1. **Confirm Backend Readiness**
   - Verify `POST /api/v1/hybrid-playlist` returns Centrifugo fields
   - Test Centrifugo message publishing

2. **Start with Kotlin Domain Layer**
   - Easiest to test
   - No external dependencies
   - Sets foundation for rest

3. **Parallel iOS Development**
   - Can develop with mock service
   - Test UI flows independently

4. **Integration Phase**
   - Connect all pieces
   - End-to-end testing

---

## Conclusion

This implementation plan follows your existing architecture patterns from the home feature, maintains clean architecture principles, and adheres to all coding standards. The approach is incremental, testable, and allows for parallel development.

The key insight is reusing the existing `CentrifugoRealtimeClient` pattern from login, making it generic through protocols, and bridging Kotlin StateFlow to Swift for reactive UI updates.

**Critical Path:** Backend API changes must be completed first. Everything else can proceed in parallel or with mock implementations.
