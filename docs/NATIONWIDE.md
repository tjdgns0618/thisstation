# Android nationwide expansion

TAGO access is now approved. The 2026-10-15 Android build contains 103 regions and 17,595 routes; see COVERAGE.md for the exact snapshot. Today the collector stopped normally at 8,500 requests. 35 TAGO cities remain pending; Yangyang returned zero routes. Collection of the remaining API-supported cities is ongoing in daily batches. iOS work is stopped at the successful unsigned build.

Request access to https://www.data.go.kr/data/15098529/openapi.do and set `TAGO_BUS_API_KEY` to the decoded key in `server/.env`. The key stays on the collection machine and must never enter the APK or Git.

Run `node --env-file=server/.env server/export-nationwide.mjs`. It fetches the actual city list, paginates routes and stops, namespaces IDs, keeps direction changes, validates coordinates and occurrence order, and writes one snapshot per supported city. `.tools/tago-cache` retains responses so collection can resume after quota exhaustion. Delete only the intended city cache when refreshing data; otherwise cached results are reused. No unsupported city is declared supported merely because it has a city code. Invalid routes are recorded in the snapshot's `rejected` field.

The app loads the validated region catalog at startup, supports searchable region selection, and loads only regional snapshots with a bounded in-memory cache. Rebuild the APK after each batch. The daily heartbeat resumes collection at 10:00 Asia/Seoul while the host and Codex are available. The collector uses a persistent Korea-date request ledger capped at 8,500 requests per day, with a migration safety reserve. Run node server/audit-coverage.mjs before rebuilding and update coverage notes. TAGO coverage must be audited; nationwide API coverage does not guarantee every rural bus route is available. Existing Seoul and Gwangju snapshots are kept.

Zero-based TAGO stop ordinals are shifted by one while preserving order. Direction codes other than 0 and 1 are displayed as route order instead of inventing an up/down direction. Unsupported-region favorites remain stored and are hidden until the region is available again.
