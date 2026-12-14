# REBS HRMS — Offline-Capable Employee Workspace

An offline-capable Flutter HRMS workspace allowing an employee to view their dashboard, check in and check out with 200m geofence validation, queue offline attendance events reliably across restarts, and apply for leave against a local mock HTTP API.

---

## 1. Completed Features

- **Employee Dashboard**
  - Displays preconfigured employee profile (`Adhithyan C U`, `EMP-1042`, `Product Engineering`), office geofence, and company timezone (`Asia/Kolkata`).
  - Displays today's attendance status (`Not Checked In`, `Checked In`, `Checked Out`), check-in/check-out times, live-ticking elapsed working duration, available leave balance, and the latest 5 attendance records.
  - Supports **Loading**, **Empty**, **Error** (with retry), and **Offline** states.
- **Attendance Check-In & Check-Out**
  - Enforces one check-in per working day, check-out only after check-in, and single session per day in the configured company timezone.
  - In-flight submission mutex + domain state validation prevents duplicate events from repeated taps.
  - Captures timestamp and GPS coordinates and validates the **200-metre** office geofence using the Haversine formula.
  - Handles location permission denied, permanently denied (with **Open App Settings** action), and unavailable GPS (with **Open GPS Settings** action), plus clear distance feedback when outside the 200m radius.
- **Offline Storage & Reliable Synchronization**
  - SQLite persistence (`sqflite`) caches employee profile, attendance records, leave balances, leave requests, and a monotonic FIFO attendance outbox (`pending_sync`, `synced`, `rejected`).
  - Preserves pending events across app restarts and displays clear `Pending Sync`, `Synced`, and `Rejected` badges on records and in the **Sync Queue & Event Ledger**.
  - Supports manual **Sync Now** and automatic sync when connectivity returns (`connectivity_plus` or toggling off simulated offline mode).
  - Handles `409 Conflict` duplicate attendance rejections (`Rejected` state) and post-commit HTTP timeouts via idempotent retries.
- **Leave Application**
  - Leave form with `Casual` / `Sick` type, Start Date, End Date, and Reason.
  - Validates start date >= company today, end date >= start date, >= 10 non-whitespace characters in reason, available balance, and no overlap with `Pending` or `Approved` requests (counting all calendar days).
  - Blocks submission while offline while keeping previously loaded requests viewable offline, and surfaces server-side `422` validation errors even when local validation passes.
- **Local Mock HTTP API & Reviewer Simulation Tools**
  - Zero-dependency Node.js mock API (`mock_api/server.js`) implementing all 6 REST endpoints and 8 repeatable scenarios.
  - In-app **Reviewer & Simulation Tools** sheet (top-right tune icon) for simulating offline mode, GPS positions/permission errors, office coordinates, API base URL, and server scenarios.

---

## 2. Architecture & Engineering Decisions

### Layered Clean Architecture

```text
lib/
├── core/
│   ├── theme/app_theme.dart          # Material 3 enterprise palette & typography
│   └── utils/
│       ├── date_time_utils.dart      # Pure company-timezone date/duration math
│       └── geo_utils.dart            # Pure Haversine distance calculation
├── domain/
│   ├── models/                       # Immutable entities (Employee, Attendance, Leave, Location, ReviewerSettings)
│   └── services/
│       ├── attendance_rules.dart     # Pure attendance validation & local+remote state projection
│       └── leave_rules.dart          # Pure leave validation, calendar day count & overlap rules
├── data/
│   ├── local/app_database.dart       # SQLite schema & queries (cached_kv, attendance_records, attendance_outbox, leave_requests)
│   ├── remote/hrms_api_client.dart   # HTTP client with explicit timeout, Idempotency-Key & X-Mock-Scenario headers
│   ├── location/location_service.dart# Geolocator wrapper + reviewer location simulator
│   └── repositories/hrms_repository.dart # Cache-first reads, outbox enqueue, FIFO idempotent sync
├── application/
│   ├── providers.dart                # Riverpod DI providers
│   ├── reviewer_controller.dart      # Simulation & connectivity override state
│   └── workspace_controller.dart     # Workspace lifecycle, auto-sync, attendance & leave actions
└── presentation/
    ├── screens/                      # HomeShell (responsive NavigationBar/NavigationRail), Dashboard, Attendance, Leave, ReviewerToolsSheet
    └── widgets/                      # StatusBadge, SyncStatusBanner, StateViews, RecordCards
```

### State Management Justification (`flutter_riverpod`)
We chose **Riverpod (`NotifierProvider` / `Provider`)** over `setState` or heavier event-bus frameworks because:
1. **Strict Separation of Concerns**: Business rules reside in pure Dart classes (`AttendanceRules`, `LeaveRules`) and repository logic (`HrmsRepository`), completely outside widget `build()` methods.
2. **Compile-Safe Dependency Injection**: `databaseProvider`, `apiClientProvider`, and `effectiveOnlineProvider` are cleanly overridden in automated widget tests without modifying production code.
3. **Predictable Async State**: `WorkspaceState` exposes explicit flags (`phase`, `isRefreshing`, `isSyncing`, `isPerformingAttendance`, `isOnline`) so UI widgets stay purely declarative.

### Dependency Choices
| Package | Purpose & Justification |
| :--- | :--- |
| `flutter_riverpod` | State management and testable dependency injection. |
| `sqflite` + `path` | ACID-compliant SQLite storage for relational outbox ordering (`AUTOINCREMENT local_seq`) and offline caching. |
| `http` | Lightweight official HTTP client with explicit timeouts and easy `MockClient` testing. |
| `connectivity_plus` | Detects network transitions to trigger automatic synchronization when connectivity returns. |
| `geolocator` | Native Android/iOS GPS acquisition and permission state inspection (`denied`, `deniedForever`, `serviceDisabled`). |
| `uuid` | Generates RFC 4122 v4 `clientEventId` / `clientRequestId` keys for idempotency. |
| `intl` | Consistent date and time formatting in the company timezone. |
| `sqflite_common_ffi` *(dev)* | Runs real SQLite persistence and reopen tests inside `flutter test` on desktop/CI without an emulator. |

---

## 3. Event Identity, Idempotency & Ordered Sync

### How Event Identity & Idempotency Work
1. When the employee taps **Check In** or **Check Out**, the app immediately generates a UUID v4 `clientEventId` and persists the event into SQLite `attendance_outbox` with `sync_state = 'pending_sync'` **before** making any HTTP call.
2. When syncing, `HrmsApiClient` sends `clientEventId` in both the JSON payload and the `Idempotency-Key` HTTP header.
3. On the server (`mock_api/server.js`), `attendanceIdempotency` stores every processed `clientEventId`. If a client retries after a network drop or **post-commit timeout** (`accept_then_timeout` scenario), the server returns `200 OK` with `idempotentReplay: true` and the original `AttendanceRecord` rather than inserting a duplicate or throwing a `409`.

### Preserving Check-In / Check-Out Ordering
- `attendance_outbox` assigns a monotonically increasing `local_seq` (`INTEGER PRIMARY KEY AUTOINCREMENT`).
- `HrmsRepository.syncPendingEvents` queries `pending_sync` rows ordered by `local_seq ASC` and processes them sequentially:
  - **Success (`200`/`201`)**: Upserts the authoritative `AttendanceRecord` into `attendance_records`, marks the outbox event `synced`, and advances to the next queued event.
  - **Transient failure (timeout, socket error, `5xx`)**: Increments `attempt_count`, records `last_error`, keeps the event `pending_sync` with the **same `clientEventId`**, and **halts the loop immediately** so a queued `check_out` is never sent ahead of an unconfirmed `check_in`.
  - **Permanent business rejection (`400`, `403`, `409`, `422`)**: Marks the event `rejected` with the server's `message` and continues processing remaining items.

---

## 4. Device-Side vs. Production Server Validation

Device-side validation gives instant UX feedback and prevents invalid offline queueing, **but must never be trusted as a security or data-integrity boundary**. A production REBS server must repeat and enforce:

1. **Authentication & Employee Identity**: Derive `employeeId` from the verified auth token/session rather than trusting a client-supplied `employeeId` field.
2. **Geofence Verification**: Recompute Haversine distance on the server against the authoritative office coordinates and radius stored in the backend (guarding against tampered payloads or modified client coordinates).
3. **Working-Day & Timezone Resolution**: Resolve `workDate` using the server's authoritative company timezone configuration, and apply timestamp sanity checks (e.g., rejecting future timestamps or stale replays beyond an allowed offline window) to detect device-clock manipulation.
4. **Attendance State Invariants**: Enforce atomic database constraints (e.g., unique `(employee_id, work_date)` session) so concurrent requests or multi-device check-ins cannot create two check-ins on the same day, nor allow `check_out` without an active `check_in` or with `check_out < check_in`.
5. **Idempotency Persistence**: Store `Idempotency-Key` / `clientEventId` inside the same database transaction as the attendance mutation so retries after mid-flight timeouts are guaranteed atomic.
6. **Leave Business Rules**: Re-validate `startDate >= companyToday`, `endDate >= startDate`, non-whitespace reason length, current leave balance (inside a transaction/row lock), overlap with `Pending`/`Approved` requests, and any manager/blackout policies.

---

## 5. Setup & Running Instructions

### Prerequisites
- Flutter SDK (`3.50.3` / Dart `3.14.3` tested)
- Node.js (`>= 18`, tested on `v22.12.0`) for the local mock HTTP API
- Android Emulator or Android device (API 21+)

### Step 1: Start the Mock HTTP API
```bash
node mock_api/server.js
```
The server listens on `http://0.0.0.0:8080`. See [`mock_api/README.md`](mock_api/README.md) for endpoint details and `curl` control examples.

### Step 2: Run the Flutter App
```bash
flutter pub get
flutter run
```
- **Android Emulator**: Connects to `http://10.0.2.2:8080` automatically.
- **Physical Android Device**: Run `adb reverse tcp:8080 tcp:8080` and set Base URL to `http://127.0.0.1:8080` in **Reviewer & Simulation Tools**, or enter your machine's LAN IP.

### Step 3: Build Installable Debug APK
```bash
flutter build apk --debug
```
Output APK: `build/app/outputs/flutter-apk/app-debug.apk`

---

## 6. How Reviewers Can Simulate Locations & Server Scenarios

Tap the **Tune icon** (top-right of the AppBar) or **"Configure"** inside Today's Attendance card to open **Reviewer & Simulation Tools**:

- **Location Simulation**:
  - `Device GPS`: Uses real `geolocator` permissions and coordinates (on Android Emulator, you can also set GPS via *Extended Controls -> Location* to `12.9715987, 77.5945627`).
  - `Sim: Inside Office (~18m)`: Simulates valid coordinates inside the 200m office radius.
  - `Sim: Outside Geofence (~450m)`: Triggers the outside-geofence validation message with exact distance.
  - `Sim: Custom Coordinates`: Enter any latitude/longitude.
  - `Sim: Permission Denied` / `Sim: Permanently Denied` / `Sim: GPS Unavailable`: Tests permission & GPS error UX including **Open App Settings** and **Open GPS Settings** actions.
- **Simulate Offline Mode**: Toggle on/off to test offline caching, offline check-in/out queueing, leave submission blocking, and automatic sync on reconnect.
- **Mock Server Scenario**: Switch between `Normal`, `Slow Network (2.5s delay)`, `Request Timeout`, `Server Accepts Then Times Out` (demonstrates idempotent timeout recovery), `Server Error (500)`, `Duplicate Attendance (409)`, `Leave Policy Rejection (422)`, and `Empty Dataset`.

---

## 7. Automated Tests

Run all unit, SQLite persistence, and widget tests:
```bash
flutter test
```
Covered scenarios:
1. `test/attendance_rules_test.dart`: Check-out without check-in rejected; duplicate same-day check-in rejected; 200m geofence enforcement; `Pending Sync` / `Synced` / `Rejected` state projection.
2. `test/offline_sync_persistence_test.dart`: Real SQLite (`sqflite_common_ffi`) persistence across database close & reopen; strict FIFO check-in -> check-out sync ordering; halted check-out on check-in timeout; idempotent retry after timeout without duplicate records; `409` conflict marked `Rejected`.
3. `test/leave_rules_test.dart`: Overlapping `Pending` and `Approved` leave dates rejected; `Rejected` requests do not block; past dates, end < start, < 10 non-whitespace reason chars, and balance overflow rejected.
4. `test/widget_test.dart`: Widget tests covering **Loading**, **Error** (with Retry), and **Pending Sync** banner/badge states.

---

## 8. Assumptions, Limitations, Unfinished Features & Time Spent

### Assumptions
- Single preconfigured employee (`EMP-1042`); authentication/session refresh is out of scope.
- One attendance session per working day with no overnight shifts; company timezone defaults to `Asia/Kolkata` (`UTC+05:30`).
- All calendar days count toward leave days (weekends and holidays ignored per prompt).

### Limitations & Unfinished Features
- **Background Sync**: Background execution while the app is terminated (e.g. WorkManager) is outside scope; pending events sync on app launch, manual **Sync Now**, or connectivity return while foregrounded.
- **Multi-Month Attendance Pagination**: Currently fetches the active company month (`?month=YYYY-MM`); historical month picker is omitted to prioritize offline sync reliability.
- **Offline Leave Queueing**: Leave applications require online connectivity per specification; offline leave drafting is not implemented.
- **iOS Build Verification**: iOS `Info.plist` permissions and ATS local-networking keys are configured, though only Android APK build and tests were executed on this Windows environment.

### Time Spent
~6.5 hours total (within the 8-hour limit):
- Architecture & Mock HTTP API: ~1.5h
- Domain rules, SQLite outbox & idempotent sync engine: ~2.0h
- UI screens, responsive layout & Reviewer Simulator: ~2.0h
- Automated tests, APK build verification & documentation: ~1.0h

---

## 9. AI Tools Disclosure

- An AI coding assistant (Antigravity / Gemini) was used to accelerate scaffolding, boilerplate generation, test authoring, and documentation drafting.
- All architecture decisions, SQLite outbox schema, idempotency contract, domain validation logic, and UI flows were reviewed, verified against `flutter analyze` and `flutter test`, and can be explained and modified directly.

---

## 10. Demonstration Video Checklist (3–5 min)

1. **Dashboard Loading**: Start `node mock_api/server.js`, set scenario to `Slow Network` (or cold launch) to show Loading state -> populated Dashboard.
2. **Online Check-In**: With `Sim: Inside Office (~18m)`, tap **Check In** -> verify `Checked In` + `Synced` badge and live elapsed timer; also briefly show `Outside Geofence` rejection.
3. **Offline Attendance Action**: Toggle **Simulate Offline Mode** ON, tap **Check Out** -> verify `Checked Out` + `Pending Sync` banner and Attendance Queue view.
4. **App Restart Persistence**: Force-close and reopen the app -> verify the pending check-out event is still preserved in `Pending Sync`.
5. **Synchronization After Reconnecting**: Toggle **Simulate Offline Mode** OFF (or tap **Sync Now**) -> verify auto-sync completes and status transitions to `Synced` (optionally demonstrate `Server Accepts Then Times Out` + retry idempotency).
6. **Leave Validation & Submission**: Open **Leave** tab -> trigger overlap/short-reason validation -> submit a valid request -> show new `Pending` request and updated available balance.
