# REBS HRMS Local Mock HTTP API

Zero-dependency Node.js mock API server (`Node >= 18`, tested on `v22.12.0`) implementing the REBS HRMS REST contract, server-side validation, idempotency ledger, and repeatable failure/edge-case scenarios.

## Running the Mock Server

From the repository root:

```bash
node mock_api/server.js
```

Optional environment variables:

```bash
PORT=8080 HOST=0.0.0.0 node mock_api/server.js
```

### Connecting from the Flutter App

- **Android Emulator**: Uses `http://10.0.2.2:8080` automatically by default.
- **Physical Android Device (USB)**: Run `adb reverse tcp:8080 tcp:8080` and set the Base URL to `http://127.0.0.1:8080` in **Reviewer & Simulation Tools** (top-right tune icon), or use your machine's LAN IP (e.g. `http://192.168.1.x:8080`).
- **iOS Simulator / Desktop**: Uses `http://127.0.0.1:8080` automatically.

---

## Implemented Endpoints

| Method | Endpoint | Purpose |
| :--- | :--- | :--- |
| `GET` | `/employee/me` | Preconfigured employee (`EMP-1042`), office geofence (`200m`), and company timezone (`Asia/Kolkata`, UTC+05:30). |
| `GET` | `/attendance?month=YYYY-MM` | Seeded historical attendance records + newly synced events for the requested month. |
| `POST` | `/attendance/events` | Validates geofence, working-day invariants, and `clientEventId` / `Idempotency-Key` before committing `check_in` or `check_out`. |
| `GET` | `/leave/balance` | Computes Casual and Sick leave balances (`total`, `used`, `pending`, `available`). |
| `GET` | `/leave/requests` | Returns employee leave requests (`pending`, `approved`, `rejected`). |
| `POST` | `/leave/requests` | Server-side validation of dates, reason length, balance, and date overlaps. |
| `GET` | `/health` | Basic server health check. |

---

## Repeatable Mock Scenarios

Scenarios can be triggered **either** from the in-app **Reviewer & Simulation Tools** sheet (sends both `X-Mock-Scenario` header and `POST /_mock/scenario`) **or** via HTTP calls to the mock control endpoints:

- `normal` — Standard fast responses with full validation and idempotency.
- `slow` — Delays responses by `2500ms` to verify loading indicators.
- `timeout` — Delays `12000ms` (exceeding the client's 6s timeout) without committing.
- `accept_then_timeout` — **Persists the attendance event and idempotency key on the server, then stalls `12000ms`** so the client experiences a timeout after server commit. Retrying with the same `clientEventId` returns `200 OK` (`idempotentReplay: true`) with zero duplicates.
- `server_error` — Returns HTTP `500` (`INTERNAL_SERVER_ERROR`).
- `duplicate_conflict` — Returns HTTP `409` (`ATTENDANCE_ALREADY_EXISTS`) for new attendance events while still honoring idempotent replays of already-committed keys.
- `leave_rejection` — Returns HTTP `422` (`SERVER_POLICY_VIOLATION`) on `POST /leave/requests` even when local validation passes.
- `empty` — Returns empty arrays (`[]`) for attendance history and leave requests to verify Empty UI states.

### Control Examples (PowerShell / curl)

```bash
# Switch to accept_then_timeout scenario
curl -X POST http://127.0.0.1:8080/_mock/scenario -H "Content-Type: application/json" -d '{"scenario":"accept_then_timeout"}'

# Check mock server state
curl http://127.0.0.1:8080/_mock/state

# Reset mock server data and scenario back to initial seed
curl -X POST http://127.0.0.1:8080/_mock/reset
```
