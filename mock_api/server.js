const http = require('node:http');
const { randomUUID } = require('node:crypto');

const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.HOST || '0.0.0.0';

const DEFAULT_OFFICE = {
  name: 'REBS HQ — Bengaluru',
  latitude: 12.9715987,
  longitude: 77.5945627,
  radiusMeters: 200,
};

const COMPANY_TIMEZONE = {
  ianaName: 'Asia/Kolkata',
  offsetMinutes: 330,
};

const EMPLOYEE = {
  employeeId: 'EMP-1042',
  name: 'Adhithyan C U',
  department: 'Product Engineering',
  role: 'Flutter Developer',
  email: 'aarav.mehta@rebs.io',
  office: DEFAULT_OFFICE,
  timezone: COMPANY_TIMEZONE,
};

function companyDateParts(date = new Date()) {
  const shifted = new Date(date.getTime() + COMPANY_TIMEZONE.offsetMinutes * 60_000);
  const year = shifted.getUTCFullYear();
  const month = String(shifted.getUTCMonth() + 1).padStart(2, '0');
  const day = String(shifted.getUTCDate()).padStart(2, '0');
  return { year, month, day, isoDate: `${year}-${month}-${day}`, shifted };
}

function addDaysToIsoDate(isoDate, deltaDays) {
  const [y, m, d] = isoDate.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + deltaDays));
  const year = dt.getUTCFullYear();
  const month = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const day = String(dt.getUTCDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

function companyIsoTimestamp(isoDate, hour, minute) {
  const offsetSign = COMPANY_TIMEZONE.offsetMinutes >= 0 ? '+' : '-';
  const absMin = Math.abs(COMPANY_TIMEZONE.offsetMinutes);
  const oh = String(Math.floor(absMin / 60)).padStart(2, '0');
  const om = String(absMin % 60).padStart(2, '0');
  const hh = String(hour).padStart(2, '0');
  const mm = String(minute).padStart(2, '0');
  return `${isoDate}T${hh}:${mm}:00.000${offsetSign}${oh}:${om}`;
}

function haversineMeters(lat1, lon1, lat2, lon2) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const R = 6371000;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c;
}

function calendarDaysInclusive(startIso, endIso) {
  const [sy, sm, sd] = startIso.split('-').map(Number);
  const [ey, em, ed] = endIso.split('-').map(Number);
  const startMs = Date.UTC(sy, sm - 1, sd);
  const endMs = Date.UTC(ey, em - 1, ed);
  return Math.floor((endMs - startMs) / 86_400_000) + 1;
}

function datesOverlap(aStart, aEnd, bStart, bEnd) {
  return aStart <= bEnd && bStart <= aEnd;
}

function createInitialState() {
  const today = companyDateParts().isoDate;

  // Seed 6 prior days of attendance so the latest 5 records are always rich
  // while today starts cleanly as "Not Checked In".
  const attendanceRecords = [];
  const seedOffsets = [
    { delta: -1, inH: 9, inM: 14, outH: 18, outM: 12 },
    { delta: -2, inH: 9, inM: 5, outH: 17, outM: 55 },
    { delta: -3, inH: 9, inM: 28, outH: 18, outM: 31 },
    { delta: -4, inH: 8, inM: 58, outH: 17, outM: 48 },
    { delta: -5, inH: 9, inM: 19, outH: 18, outM: 4 },
    { delta: -6, inH: 9, inM: 11, outH: 18, outM: 20 },
  ];

  for (const s of seedOffsets) {
    const workDate = addDaysToIsoDate(today, s.delta);
    attendanceRecords.push({
      id: `att-${workDate}`,
      employeeId: EMPLOYEE.employeeId,
      workDate,
      checkInAt: companyIsoTimestamp(workDate, s.inH, s.inM),
      checkInLat: DEFAULT_OFFICE.latitude + 0.00012,
      checkInLng: DEFAULT_OFFICE.longitude - 0.00008,
      checkInEventId: `seed-in-${workDate}`,
      checkOutAt: companyIsoTimestamp(workDate, s.outH, s.outM),
      checkOutLat: DEFAULT_OFFICE.latitude + 0.00005,
      checkOutLng: DEFAULT_OFFICE.longitude + 0.00011,
      checkOutEventId: `seed-out-${workDate}`,
      status: 'checked_out',
    });
  }

  const leaveRequests = [
    {
      id: 'leave-seed-1',
      clientRequestId: 'seed-leave-req-1',
      employeeId: EMPLOYEE.employeeId,
      leaveType: 'casual',
      startDate: addDaysToIsoDate(today, 10),
      endDate: addDaysToIsoDate(today, 11),
      days: 2,
      reason: 'Attending cousin wedding out of town.',
      status: 'pending',
      createdAt: new Date(Date.now() - 86_400_000).toISOString(),
    },
    {
      id: 'leave-seed-2',
      clientRequestId: 'seed-leave-req-2',
      employeeId: EMPLOYEE.employeeId,
      leaveType: 'sick',
      startDate: addDaysToIsoDate(today, -12),
      endDate: addDaysToIsoDate(today, -12),
      days: 1,
      reason: 'Migraine and doctor consultation.',
      status: 'approved',
      createdAt: new Date(Date.now() - 14 * 86_400_000).toISOString(),
    },
    {
      id: 'leave-seed-3',
      clientRequestId: 'seed-leave-req-3',
      employeeId: EMPLOYEE.employeeId,
      leaveType: 'casual',
      startDate: addDaysToIsoDate(today, -20),
      endDate: addDaysToIsoDate(today, -18),
      days: 3,
      reason: 'Short family trip planned earlier.',
      status: 'rejected',
      rejectionReason: 'Critical sprint release window.',
      createdAt: new Date(Date.now() - 25 * 86_400_000).toISOString(),
    },
  ];

  return {
    activeScenario: 'normal',
    attendanceRecords,
    attendanceIdempotency: new Map(),
    leaveRequests,
    leaveIdempotency: new Map(),
    baseQuota: {
      casual: 12,
      sick: 8,
    },
  };
}

let state = createInitialState();

function computeLeaveBalance() {
  const tally = {
    casual: { total: state.baseQuota.casual, used: 0, pending: 0, available: state.baseQuota.casual },
    sick: { total: state.baseQuota.sick, used: 0, pending: 0, available: state.baseQuota.sick },
  };
  for (const req of state.leaveRequests) {
    const bucket = tally[req.leaveType];
    if (!bucket) continue;
    if (req.status === 'approved') {
      bucket.used += req.days;
    } else if (req.status === 'pending') {
      bucket.pending += req.days;
    }
  }
  tally.casual.available = Math.max(0, tally.casual.total - tally.casual.used - tally.casual.pending);
  tally.sick.available = Math.max(0, tally.sick.total - tally.sick.used - tally.sick.pending);
  return {
    employeeId: EMPLOYEE.employeeId,
    casual: tally.casual,
    sick: tally.sick,
    totalAvailable: tally.casual.available + tally.sick.available,
  };
}

function sendJson(res, statusCode, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Content-Type, Idempotency-Key, X-Mock-Scenario',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  });
  res.end(body);
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1_000_000) {
        reject(new Error('Payload too large'));
      }
    });
    req.on('end', () => {
      if (!data.trim()) return resolve({});
      try {
        resolve(JSON.parse(data));
      } catch (err) {
        reject(err);
      }
    });
    req.on('error', reject);
  });
}

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const VALID_SCENARIOS = new Set([
  'normal',
  'slow',
  'timeout',
  'accept_then_timeout',
  'server_error',
  'duplicate_conflict',
  'leave_rejection',
  'empty',
]);

async function handleRequest(req, res) {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Headers': 'Content-Type, Idempotency-Key, X-Mock-Scenario',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    });
    return res.end();
  }

  const parsedUrl = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const pathname = parsedUrl.pathname;
  const headerScenario = req.headers['x-mock-scenario'];
  const scenario =
    typeof headerScenario === 'string' && VALID_SCENARIOS.has(headerScenario)
      ? headerScenario
      : state.activeScenario;

  console.log(`[${new Date().toISOString()}] ${req.method} ${pathname}${parsedUrl.search} (scenario=${scenario})`);

  // Mock control endpoints bypass simulated failures so reviewers can always control the server
  if (pathname === '/_mock/state' && req.method === 'GET') {
    return sendJson(res, 200, {
      activeScenario: state.activeScenario,
      validScenarios: Array.from(VALID_SCENARIOS),
      attendanceCount: state.attendanceRecords.length,
      leaveRequestCount: state.leaveRequests.length,
      idempotencyKeysCount: state.attendanceIdempotency.size + state.leaveIdempotency.size,
    });
  }

  if (pathname === '/_mock/scenario' && req.method === 'POST') {
    const body = await readJsonBody(req);
    if (!body.scenario || !VALID_SCENARIOS.has(body.scenario)) {
      return sendJson(res, 400, {
        code: 'INVALID_SCENARIO',
        message: `Scenario must be one of: ${Array.from(VALID_SCENARIOS).join(', ')}`,
      });
    }
    state.activeScenario = body.scenario;
    return sendJson(res, 200, { activeScenario: state.activeScenario });
  }

  if (pathname === '/_mock/reset' && req.method === 'POST') {
    state = createInitialState();
    return sendJson(res, 200, { reset: true, activeScenario: state.activeScenario });
  }

  if (pathname === '/health' && req.method === 'GET') {
    return sendJson(res, 200, { ok: true, service: 'rebs-hrms-mock-api' });
  }

  // Apply global pre-response scenario behaviors
  if (scenario === 'slow') {
    await delay(2500);
  } else if (scenario === 'timeout') {
    await delay(12_000);
    if (res.writableEnded || res.destroyed) return;
    return sendJson(res, 504, { code: 'GATEWAY_TIMEOUT', message: 'Simulated timeout.' });
  } else if (scenario === 'server_error') {
    return sendJson(res, 500, {
      code: 'INTERNAL_SERVER_ERROR',
      message: 'Simulated server error (500) from mock API.',
    });
  }

  // 1. GET /employee/me
  if (pathname === '/employee/me' && req.method === 'GET') {
    return sendJson(res, 200, EMPLOYEE);
  }

  // 2. GET /attendance?month=YYYY-MM
  if (pathname === '/attendance' && req.method === 'GET') {
    if (scenario === 'empty') {
      return sendJson(res, 200, {
        month: parsedUrl.searchParams.get('month') || companyDateParts().isoDate.slice(0, 7),
        timezone: COMPANY_TIMEZONE,
        records: [],
      });
    }
    const month = parsedUrl.searchParams.get('month');
    const records = month
      ? state.attendanceRecords.filter((r) => r.workDate.startsWith(month))
      : [...state.attendanceRecords];
    records.sort((a, b) => b.workDate.localeCompare(a.workDate));
    return sendJson(res, 200, {
      month: month || 'all',
      timezone: COMPANY_TIMEZONE,
      records,
    });
  }

  // 3. POST /attendance/events
  if (pathname === '/attendance/events' && req.method === 'POST') {
    const body = await readJsonBody(req);
    const clientEventId = body.clientEventId || req.headers['idempotency-key'];
    const { employeeId, type, occurredAt, latitude, longitude } = body;

    if (!clientEventId || !type || !occurredAt || typeof latitude !== 'number' || typeof longitude !== 'number') {
      return sendJson(res, 400, {
        code: 'INVALID_PAYLOAD',
        message: 'clientEventId, type, occurredAt, latitude, and longitude are required.',
      });
    }

    if (employeeId && employeeId !== EMPLOYEE.employeeId) {
      return sendJson(res, 403, {
        code: 'FORBIDDEN_EMPLOYEE',
        message: 'Employee mismatch.',
      });
    }

    if (type !== 'check_in' && type !== 'check_out') {
      return sendJson(res, 400, {
        code: 'INVALID_EVENT_TYPE',
        message: 'type must be check_in or check_out.',
      });
    }

    // Idempotency check BEFORE conflict/validation mutation:
    // If this exact clientEventId was already accepted (even during an earlier accept_then_timeout),
    // return 200 OK with the previously recorded result and do NOT duplicate!
    if (state.attendanceIdempotency.has(clientEventId)) {
      const previous = state.attendanceIdempotency.get(clientEventId);
      return sendJson(res, 200, {
        accepted: true,
        idempotentReplay: true,
        record: previous.record,
      });
    }

    if (scenario === 'duplicate_conflict') {
      return sendJson(res, 409, {
        code: 'ATTENDANCE_ALREADY_EXISTS',
        message: 'Attendance for this working day already exists on the server (simulated conflict).',
      });
    }

    // Server-side geofence validation (must never trust client validation alone)
    const distanceMeters = haversineMeters(
      latitude,
      longitude,
      DEFAULT_OFFICE.latitude,
      DEFAULT_OFFICE.longitude
    );
    if (distanceMeters > DEFAULT_OFFICE.radiusMeters) {
      return sendJson(res, 422, {
        code: 'OUTSIDE_GEOFENCE',
        message: `Location is ${Math.round(distanceMeters)}m from office (limit ${DEFAULT_OFFICE.radiusMeters}m).`,
        distanceMeters: Math.round(distanceMeters),
      });
    }

    const parsedOccurred = new Date(occurredAt);
    if (Number.isNaN(parsedOccurred.getTime())) {
      return sendJson(res, 400, {
        code: 'INVALID_TIMESTAMP',
        message: 'occurredAt must be a valid ISO-8601 timestamp.',
      });
    }

    const workDate = companyDateParts(parsedOccurred).isoDate;
    let record = state.attendanceRecords.find((r) => r.workDate === workDate);

    if (type === 'check_in') {
      if (record) {
        return sendJson(res, 409, {
          code: 'ATTENDANCE_ALREADY_EXISTS',
          message: `Check-in already exists for ${workDate}.`,
        });
      }
      record = {
        id: `att-${workDate}`,
        employeeId: EMPLOYEE.employeeId,
        workDate,
        checkInAt: parsedOccurred.toISOString(),
        checkInLat: latitude,
        checkInLng: longitude,
        checkInEventId: clientEventId,
        checkOutAt: null,
        checkOutLat: null,
        checkOutLng: null,
        checkOutEventId: null,
        status: 'checked_in',
      };
      state.attendanceRecords.unshift(record);
    } else {
      // check_out
      if (!record || !record.checkInAt) {
        return sendJson(res, 409, {
          code: 'CHECK_IN_REQUIRED',
          message: `Cannot check out for ${workDate} without an active check-in.`,
        });
      }
      if (record.checkOutAt) {
        return sendJson(res, 409, {
          code: 'ATTENDANCE_ALREADY_EXISTS',
          message: `Check-out already exists for ${workDate}.`,
        });
      }
      if (parsedOccurred.getTime() < new Date(record.checkInAt).getTime()) {
        return sendJson(res, 422, {
          code: 'INVALID_SEQUENCE',
          message: 'Check-out timestamp cannot be earlier than check-in timestamp.',
        });
      }
      record.checkOutAt = parsedOccurred.toISOString();
      record.checkOutLat = latitude;
      record.checkOutLng = longitude;
      record.checkOutEventId = clientEventId;
      record.status = 'checked_out';
    }

    // Store idempotency record BEFORE sending response
    state.attendanceIdempotency.set(clientEventId, {
      record: { ...record },
      recordedAt: new Date().toISOString(),
    });

    // Special scenario: Server accepted & persisted the event, then response times out!
    if (scenario === 'accept_then_timeout') {
      console.log(`  -> Persisted event ${clientEventId}; stalling response to simulate post-commit timeout.`);
      await delay(12_000);
      if (res.writableEnded || res.destroyed) return;
      return sendJson(res, 504, { code: 'GATEWAY_TIMEOUT', message: 'Post-commit timeout.' });
    }

    return sendJson(res, 201, {
      accepted: true,
      idempotentReplay: false,
      record,
    });
  }

  // 4. GET /leave/balance
  if (pathname === '/leave/balance' && req.method === 'GET') {
    return sendJson(res, 200, computeLeaveBalance());
  }

  // 5. GET /leave/requests
  if (pathname === '/leave/requests' && req.method === 'GET') {
    if (scenario === 'empty') {
      return sendJson(res, 200, { requests: [] });
    }
    const sorted = [...state.leaveRequests].sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return sendJson(res, 200, { requests: sorted });
  }

  // 6. POST /leave/requests
  if (pathname === '/leave/requests' && req.method === 'POST') {
    const body = await readJsonBody(req);
    const clientRequestId = body.clientRequestId || req.headers['idempotency-key'] || randomUUID();
    const { leaveType, startDate, endDate, reason } = body;

    if (state.leaveIdempotency.has(clientRequestId)) {
      return sendJson(res, 200, {
        accepted: true,
        idempotentReplay: true,
        request: state.leaveIdempotency.get(clientRequestId),
        balance: computeLeaveBalance(),
      });
    }

    if (scenario === 'leave_rejection') {
      return sendJson(res, 422, {
        code: 'SERVER_POLICY_VIOLATION',
        field: 'dates',
        message: 'Department blackout period: leave cannot be approved for these dates (server rule).',
      });
    }

    if (leaveType !== 'casual' && leaveType !== 'sick') {
      return sendJson(res, 422, {
        code: 'INVALID_LEAVE_TYPE',
        field: 'leaveType',
        message: 'Leave type must be casual or sick.',
      });
    }

    const isoDateRegex = /^\d{4}-\d{2}-\d{2}$/;
    if (!isoDateRegex.test(startDate || '') || !isoDateRegex.test(endDate || '')) {
      return sendJson(res, 422, {
        code: 'INVALID_DATE_FORMAT',
        field: 'dates',
        message: 'startDate and endDate must be YYYY-MM-DD.',
      });
    }

    const companyToday = companyDateParts().isoDate;
    if (startDate < companyToday) {
      return sendJson(res, 422, {
        code: 'PAST_START_DATE',
        field: 'startDate',
        message: `Start date (${startDate}) cannot be before today (${companyToday}).`,
      });
    }

    if (endDate < startDate) {
      return sendJson(res, 422, {
        code: 'END_BEFORE_START',
        field: 'endDate',
        message: 'End date cannot be before start date.',
      });
    }

    const nonWhitespaceLen = String(reason || '').replace(/\s+/g, '').length;
    if (nonWhitespaceLen < 10) {
      return sendJson(res, 422, {
        code: 'REASON_TOO_SHORT',
        field: 'reason',
        message: 'Reason must contain at least 10 non-whitespace characters.',
      });
    }

    const requestedDays = calendarDaysInclusive(startDate, endDate);
    const balance = computeLeaveBalance();
    const availableForType = balance[leaveType].available;
    if (requestedDays > availableForType) {
      return sendJson(res, 422, {
        code: 'INSUFFICIENT_LEAVE_BALANCE',
        field: 'dates',
        message: `Requested ${requestedDays} day(s) exceeds available ${leaveType} balance (${availableForType}).`,
      });
    }

    const overlapping = state.leaveRequests.find(
      (r) =>
        (r.status === 'pending' || r.status === 'approved') &&
        datesOverlap(startDate, endDate, r.startDate, r.endDate)
    );
    if (overlapping) {
      return sendJson(res, 422, {
        code: 'OVERLAPPING_LEAVE_DATES',
        field: 'dates',
        message: `Selected dates overlap with existing ${overlapping.status} request (${overlapping.startDate} to ${overlapping.endDate}).`,
      });
    }

    const created = {
      id: `leave-${randomUUID().slice(0, 8)}`,
      clientRequestId,
      employeeId: EMPLOYEE.employeeId,
      leaveType,
      startDate,
      endDate,
      days: requestedDays,
      reason: String(reason).trim(),
      status: 'pending',
      createdAt: new Date().toISOString(),
    };

    state.leaveRequests.unshift(created);
    state.leaveIdempotency.set(clientRequestId, created);

    return sendJson(res, 201, {
      accepted: true,
      idempotentReplay: false,
      request: created,
      balance: computeLeaveBalance(),
    });
  }

  return sendJson(res, 404, {
    code: 'NOT_FOUND',
    message: `Route ${req.method} ${pathname} not found.`,
  });
}

const server = http.createServer((req, res) => {
  handleRequest(req, res).catch((err) => {
    console.error('Unhandled mock API error:', err);
    if (!res.headersSent) {
      sendJson(res, 500, { code: 'MOCK_SERVER_ERROR', message: err.message });
    }
  });
});

server.listen(PORT, HOST, () => {
  console.log(`REBS HRMS Mock API listening on http://${HOST}:${PORT}`);
  console.log('Control endpoints: GET /_mock/state, POST /_mock/scenario, POST /_mock/reset');
});
