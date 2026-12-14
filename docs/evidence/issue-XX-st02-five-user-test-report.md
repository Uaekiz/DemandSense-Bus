# ST-02 — Five-User API-Based Simulation Test Report

**Project:** DemandSense Bus  
**Test:** ST-02 — Five-User API-Based Simulation  
**Execution Date:** December 14, 2026  
**Environment:** Local Windows development environment  
**API Base URL:** `http://127.0.0.1:8000/api/v1`  
**Execution Method:** Five independent synthetic user accounts using separate JWT access tokens.

## 1. Test Objective

The objective of this test was to verify that five independent user accounts can authenticate, submit LINE_TRACKING events through the REST API, contribute to the demand score, and are protected by the 900-second cooldown mechanism.

## 2. Test Environment

- Operating System: Windows
- Backend: FastAPI
- Database: PostgreSQL
- API Server: Uvicorn
- Authentication: JWT Bearer Tokens
- Test Users: 5 synthetic accounts
- Target Line ID: 1
- Event Type: LINE_TRACKING

All five accounts were accessed from a single computer. Each account used its own authentication token.

## 3. User Authentication Results

| User | User ID | Authentication |
|---|---:|---|
| synthetic01 | 3 | PASS |
| synthetic02 | 4 | PASS |
| synthetic03 | 5 | PASS |
| synthetic04 | 6 | PASS |
| synthetic05 | 7 | PASS |

**Result:** 5 out of 5 users authenticated successfully.

## 4. Event Submission Results

Each authenticated user submitted one LINE_TRACKING event for line ID 1.

| User | Event ID | Status | Points |
|---|---:|---|---:|
| synthetic01 | 449 | ACCEPTED | 3 |
| synthetic02 | 450 | ACCEPTED | 3 |
| synthetic03 | 451 | ACCEPTED | 3 |
| synthetic04 | 452 | ACCEPTED | 3 |
| synthetic05 | 453 | ACCEPTED | 3 |
| **Total** | | **5 ACCEPTED** | **15** |

All five event submissions were accepted by the backend.

## 5. Demand Score Verification

The demand endpoint was queried before and after event submission.

| Metric | Before | After |
|---|---:|---:|
| Current Score | 0 | 15 |
| Baseline Score | 10.0 | 10.0 |
| Ratio | 0.0 | 1.5 |
| Category | QUIETER | BUSIER |

The demand score increased by 15 points, matching the total contribution from the five accepted events.

The category changed from QUIETER to BUSIER.

## 6. Cooldown Protection Verification

After the initial accepted event, synthetic01 submitted another LINE_TRACKING event for the same line before the cooldown period expired.

**API Response:**

- Status: `SUPPRESSED_COOLDOWN`
- Points: 0
- Event ID: null
- Retry After: 804 seconds

The backend correctly suppressed the repeated contribution and prevented additional points from being awarded.

**Result: PASS**

## 7. Acceptance Criteria

| Acceptance Criterion | Result |
|---|---|
| Five independent accounts can authenticate | PASS |
| Each account can submit a LINE_TRACKING event | PASS |
| All five initial events are accepted | PASS |
| Each accepted event awards 3 points | PASS |
| Demand score reflects all accepted contributions | PASS |
| Repeated contribution is blocked by cooldown | PASS |

## 8. Test Limitations

- All five accounts were operated from a single computer.
- Requests were sent sequentially, not concurrently.
- This test does not represent a real multi-device or high-load performance test.
- The test verifies API integration, score aggregation, and cooldown behavior for five independent user accounts.

## 9. Final Result

**Overall Result: PASS**

The five-user API-based simulation test successfully verified independent user authentication, event submission, demand score aggregation, and cooldown protection.

The backend accepted all five initial contributions, increased the demand score from 0 to 15, and correctly suppressed a repeated contribution from the same user within the cooldown period.