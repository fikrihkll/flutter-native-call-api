# voip_call

A Flutter VoIP calling app that uses the **native OS calling frameworks** to show
real, system-level call UI (full-screen incoming call, lock-screen answer/decline,
the ongoing-call banner) — the same UI a normal phone call gets.

## Getting started

```bash
flutter pub get
# regenerate the Pigeon bridge after editing pigeons/voip_api.dart:
dart run pigeon --input pigeons/voip_api.dart
flutter run
```

**Requirements:** Android `minSdk 26+`, a Firebase project (`google-services.json` /
`GoogleService-Info.plist`), and — for iOS VoIP pushes — a PushKit-enabled
provisioning profile.

### Testing an incoming call (FCM)

There is no real signalling backend yet, so you simulate an incoming call by
sending an FCM data message to the device. The `[fcm-backend/](fcm-backend/)`
folder holds a small Python script (`send_fcm.py`, standard library only — needs
`python3` and `openssl`) that does this, and the root `Makefile` wraps it.

**First, add the** `firebase-admin.json` to `fcm-backend/firebase-admin.json`. It holds a private key.
> Fikri will give the firebase-admin.json

1. **Run the app** and grab the FCM token from the launch log — `main.dart` prints a line like:
  ```bash
    FCM token: dK3x9f...long-token...
  ```
2. **Fire a simulated incoming call** with the token:
  ```bash
   make call TOKEN=<fcm-token>
  ```
   Optional overrides:
   Each run auto-generates a unique `CALL_ID` (override with `CALL_ID=...`). Run
   `make help` for the full list. The device should ring immediately.



## The idea in one paragraph

Each OS has a dedicated calling framework that gives you native call UI, correct audio routing, and the ability to ring even when the app is killed. So we let the **native side own the call**, let **Flutter own the in-app UI**, and connect the two with **Pigeon** (a code generator that creates type-safe channels between Dart and Kotlin/Swift). When a call actually connects, we spin up a **second, headless Flutter engine** to run the media/WebSocket logic in Dart.

## The three building blocks



### 1. Native Telecom / CallKit (the call owner)

- **Android** → Jetpack `androidx.core.telecom` (`CallsManager`), backed by the
system Telecom / ConnectionService. Lives in `TelecomVoipService`.
- **iOS** → **CallKit** (`CXProvider`) + **PushKit** for VoIP pushes. Lives in
`CallKitManager` / `PushKitManager`.

The OS handles ringtone, call UI, lock-screen actions, and audio focus for us.
Pushes arrive over **FCM** (Android) and **APNs VoIP / PushKit** (iOS).

### 2. Pigeon (the bridge)

All Dart ↔ native communication is defined once in
`[pigeons/voip_api.dart](pigeons/voip_api.dart)` and code-generated into Dart, Kotlin,
and Swift. No stringly-typed method channels — everything is type-checked.

Two directions:

- `VoipHostApi` — Flutter → native commands (`answerCall`, `rejectCall`,
`endCall`, `muteCall`, `makeCall`).
- `VoipFlutterApi` — native → Flutter events (`onIncomingCall`, `onCallAnswered`,
`onCallStateChanged`, …).



### 3. The headless Flutter engine (the media worker)

When a call reaches the **ACTIVE** state, the native side spawns a **second Flutter
engine** — no UI, its own isolate — via a `FlutterEngineGroup` (so it shares the
snapshot with the UI engine and starts in tens of milliseconds).

**Why a headless engine instead of just using the UI engine?**

- **The call must outlive the UI (Android).** This is the main reason. On Android the
**process** and the **Activity** have independent lifecycles: swiping the app away
destroys the Activity — and with it the UI Flutter engine — while the
`TelecomVoipService` foreground service keeps the **process** alive. The headless
engine is a **process-level singleton** owned by `VoipEngineHost` (built from the
application context, never attached to any Activity), so it — and its WebSocket/audio
— survives that "UI gone, process alive" state. If media ran in the UI engine, swiping
the app away mid-call would drop the call.
  > **iOS behaves differently.** There is no process/Activity split — the UI and
  > everything else share one process. During an active call the `audio`/`voip`
  > background modes and the system-level CallKit call keep the **whole app** alive;
  > iOS protects an active-call app from being torn down (in practice you can't even
  > force-quit it from the app switcher mid-call, as you can verify with WhatsApp). So
  > iOS never enters the Android "UI dead, call alive" state — the headless engine's
  > survival role is really an Android concern. On iOS its value is code reuse and
  > being able to run Dart when PushKit wakes the app with no UI.
- **Reuse the Dart code.** The signalling / WebSocket / media logic is written once in
Dart (`[lib/voip/voip_media_service.dart](lib/voip/voip_media_service.dart)`) and
runs the same whether the app is foreground, background, or killed.
- **Per-call isolation.** The media engine is scoped to the call: it starts on ACTIVE
and is destroyed on cleanup, in its own isolate, sharing no state with the UI.
- **(iOS) it may be the only Dart isolate around.** Answering from the CallKit
lock-screen UI activates audio without necessarily creating the `FlutterViewController`,
so on iOS the headless engine can be the sole running isolate. On Android the answer
path always launches `MainActivity`, so this doesn't apply there.

It talks to native over its **own** Pigeon channels (`VoipMediaFlutterApi` /
`VoipMediaHostApi`) on its own binary messenger, so there is no collision with the
UI engine's channels.

## Call flows



### Incoming call

```mermaid
sequenceDiagram
    participant Server as Backend
    participant Push as FCM / PushKit
    participant Native as Native (Telecom / CallKit)
    participant UI as Flutter UI engine
    participant Media as Headless media engine

    Server->>Push: VoIP push (call_id, caller info)
    Push->>Native: onMessageReceived / didReceiveIncomingPush
    Native->>Native: Register call with Telecom/CallKit
    Native->>Native: Ring + post full-screen / call notification
    Native-->>UI: VoipFlutterApi.onIncomingCall  (buffered if engine not ready)
    UI->>UI: Router shows IncomingCallScreen

    Note over Native,UI: User taps Answer (native UI or in-app)
    UI->>Native: VoipHostApi.answerCall(callId)
    Native->>Native: Set call ACTIVE + startForeground
    Native-->>UI: onCallAnswered → OngoingCallScreen

    Native->>Media: spawn engine (voipMain) on ACTIVE
    Native->>Media: VoipMediaFlutterApi.connectMedia(session)
    Media->>Media: Open WebSocket + start media
    Media-->>Native: VoipMediaHostApi.onMediaConnected
```



Notes:

- If the app was **killed**, native handles everything up to the answer; the
`onIncomingCall` event is **buffered** (`VoipCallManager.pendingIncomingCall`) and
flushed once the Flutter engine attaches in `MainActivity`.
- On Android the ringing state uses `startService` (not foreground) — `startForeground`
is only required once the call is **answered**.



### Outgoing call

```mermaid
sequenceDiagram
    participant UI as Flutter UI engine
    participant Native as Native (Telecom / CallKit)
    participant Media as Headless media engine

    UI->>Native: VoipHostApi.makeCall(callId, callee)
    Native->>Native: addCall(DIRECTION_OUTGOING) + startForeground
    Native-->>UI: onOutgoingCall → OngoingCallScreen (DIALING)

    Note over Native: Callee answers (signalling)
    Native->>Native: Set call ACTIVE
    Native-->>UI: onCallStateChanged("ACTIVE")

    Native->>Media: spawn engine (voipMain) on ACTIVE
    Native->>Media: connectMedia(session)
    Media->>Media: Open WebSocket + start media
    Media-->>Native: onMediaConnected
```





### Ending / rejecting a call

```mermaid
sequenceDiagram
    participant UI as Flutter UI engine
    participant Native as Native (Telecom / CallKit)
    participant Media as Headless media engine

    UI->>Native: endCall / rejectCall(callId)
    Native->>Native: Disconnect call + cancel notification
    Native->>Media: disconnectMedia + destroy engine
    Native-->>UI: onCallEnded / onCallStateChanged → HomeScreen
```





## Project map


| Where                                | What                                                         |
| ------------------------------------ | ------------------------------------------------------------ |
| `pigeons/voip_api.dart`              | Single source of truth for all Dart ↔ native channels        |
| `lib/main.dart`                      | UI engine `main()` **and** headless `voipMain()` entrypoints |
| `lib/voip_call_handler.dart`         | Receives native events, drives the UI (`go_router`)          |
| `lib/voip/voip_media_service.dart`   | Media/WebSocket logic that runs in the headless engine       |
| `android/.../TelecomVoipService.kt`  | Android call lifecycle via Jetpack Telecom                   |
| `android/.../VoipEngineHost.kt`      | Spawns/destroys the headless engine (Android)                |
| `android/.../FcmMessagingService.kt` | Receives FCM VoIP pushes                                     |
| `ios/Runner/CallKitManager.swift`    | iOS call lifecycle via CallKit                               |
| `ios/Runner/VoipEngineHost.swift`    | Spawns/destroys the headless engine (iOS)                    |
| `ios/Runner/PushKitManager.swift`    | Receives APNs VoIP pushes                                    |


> The media/WebSocket layer is currently **stubbed** (`lib/voip/stub/`*,
> `wss://stub.invalid/voip`) — swap in your real signalling endpoint to go live.

