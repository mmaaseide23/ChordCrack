# ChordCrack account deletion

The authenticated endpoint, database guards and hourly receipt cleanup are deployed.
Disposable email accounts verified the native sign-in, restart and deletion path,
including a separate identical-request retry. Apple revocation has fixture coverage.
A live disposable Apple identity is still needed to verify provider revocation.

## Contract

POST `/functions/v1/delete-account`, JSON, current Supabase Bearer session:

```json
{"confirmation":"DELETE","apple_authorization_code":"optional fresh Apple authorization code"}
```

No target user ID is accepted. The server resolves the current account with
Supabase Auth, not by decoding unverified claims. A caller-supplied identity or
unexpected body key fails. Apple accounts require a newly obtained code unless
a previously verified encrypted revocation token or completed revocation state
is already retained for this deletion. Exchange verifies Apple's signed JWT,
issuer, exact native audience, time and subject against the linked identity.

Success is only after Supabase account data, identity and Auth absence verify:

```json
{"status":"deleted","user_id":"the authenticated UUID","auth_deleted":true,"data_deleted":true,"apple_revoked":true}
```

For a non-Apple account, `apple_revoked` is `"not_required"`. The client must
compare the receipt UUID to the frozen initiating account, then clear local
state. `data_deleted` refers to the inspected Supabase application inventory,
not already transmitted Firebase diagnostics/backups under retention policy.

Fixed errors include `unauthorized`, `invalid_request`,
`apple_reauthorization_required`, `apple_identity_mismatch`,
`apple_unavailable`, `deletion_in_progress`, `deletion_unavailable`,
`deletion_incomplete`. Never display raw provider/database errors or log tokens.
A timeout or failure is not proof that nothing happened. The native client freezes the account context and original bearer in memory for
one bounded same-request retry. It does not persist credentials or promise
recovery across app restarts. If that retry cannot verify completion, it shows
an uncertain outcome rather than claiming deletion. Any future persistent retry
state needs separate secure-storage design and authorization. A service-only
record stores a SHA-256 hash of the already-validated bearer, account UUID and
revocation status before Auth removal. The identical bearer can recover after
Auth removal only after read-only absence verification. No raw token is stored.
Recovery lookup expires after 24 hours and remains subject to the gateway JWT
expiry; if that window passed, show uncertain completion and use support rather
than automatically creating a new account.

## Safety and ordering

- Enabled only with explicit server `CHORDCRACK_DELETION_ENABLED=true`.
- Every public deletion RPC is service-role-only; private state has no client
  grants. The mobile app must never receive the service key.
- Strict public-table allowlist and **zero Storage buckets/objects** preflight. The current app
  has curated avatar IDs, not uploaded avatar files. Unexpected tables or any storage objects, including service-created objects without an owner,
  fail closed until a reviewed cleanup implementation exists.
- After explicit deletion starts, application writes and new identity linking
  are blocked. Advisory locks serialize already-started writes and deletion.
  Reads remain subject to normal existing RLS. Service writes cannot bypass the
  freeze: only DELETE inside verified scoped cleanup is exempt. Two deleting
  friends can remove their relationship without mutually locking each other.
  New Apple identities and unlinking are blocked until verified final Auth
  cascade; begin checks the Apple subject atomically with this barrier.
- A bounded lease prevents concurrent requests. Failed requests release only
  their own lease; uncertain workers can expire and be retried. The account stays
  in deletion state, preventing late writes during provider/Admin outages.
- Apple refresh token is encrypted with AES-256-GCM and account-bound AAD before
  revocation, so a consumed code is not needed again if a later operation fails.
  No ciphertext is returned to normal clients. Revocation must succeed before
  application cleanup, and encrypted token is removed after success.
- Application-row cleanup is transactional. Admin Auth deletion happens last.
  If Admin deletion fails, retry from retained state; never report success.
- Auth deletion cascades private state. Stale JWT writes are still rejected
  because guard checks the account continues to exist, not just deletion state.

## Required deployment gates

1. Inspect the **actual** ChordCrack production table/column/FK/trigger inventory
   read-only. Current migration expects user_stats, game_sessions,
   user_achievements, user_privacy_settings, friends, profile_avatars, optional
   daily_riff_results and the achievements catalog. Unknown tables intentionally
   block. Inspect triggers for side effects, provider identities, storage
   ownership columns and any external retention commitments. Do not weaken the
   allowlist just to get deployment through.
2. Independent security review and repeat fixture tests.
3. Explicitly authorize migration/Edge deployment for the existing ChordCrack
   project and any Apple key creation/server-secret transmission.
4. Provision ChordCrack-only Apple key/client configuration and a random 32-byte
   token-encryption key in server-only secrets. Required values:
   `CHORDCRACK_APPLE_TEAM_ID`, `CHORDCRACK_APPLE_KEY_ID`,
   `CHORDCRACK_APPLE_CLIENT_ID`, `CHORDCRACK_APPLE_PRIVATE_KEY`,
   `CHORDCRACK_APPLE_TOKEN_ENCRYPTION_KEY` (base64). Supabase service credentials
   come only from the managed server environment. Never commit/echo them.
5. Deploy with feature disabled, verify RPC grants, unauthenticated denials and
   exact manifest. Do not disable gateway JWT verification as a workaround.
6. Use explicitly approved disposable accounts for hosted email and real Apple
   reauthorization/revocation lifecycle tests. Permanent test-account deletion
   may require its own direct action-time user confirmation. Verify all related
   rows, Auth login/session and storage absent, while another account is intact.
7. Configure and verify daily removal of expired private deletion receipts;
   request paths opportunistically purge them, but inactivity must not extend
   the documented retention indefinitely. Maximum lookup 24h; original bearer
   may expire earlier. Verify post-delete lost-response recovery before launch.
8. Test outage/lease/retry and client wrong-account/cancellation paths, then
   enable and submit a rebuilt, independently reviewed App Store candidate.

## Local tests

```
node --experimental-strip-types --test backend-account-deletion-tests/*.test.mjs
python3 backend-account-deletion-tests/database.py
```

The latter starts installed PostgreSQL 17 on an isolated temporary Unix socket,
with TCP disabled, fictional users only, and stops it in finally. Artifacts stay
in `/tmp`. It does not connect to Supabase or use any account credentials.

Known operational requirement: once explicit deletion begins, the account is
write-frozen until deletion finishes. Build a support recovery procedure for
persistent provider failures; never directly clear deletion state after Apple
revocation or partial cleanup. The strict manifest means schema updates need a
coordinated reviewed lifecycle update.

Concurrency note: begin/final Auth deletion use auth-row then advisory-lock
order. SQL deadlock/lock-timeout errors from other legacy FK writers are
transient failures, never success; retry after rollback. Production trigger/FK
inspection and hosted concurrency tests remain required.

## SCIM-linked account protection

The prepared migration refuses deletion for a target linked in auth.scim_users,
whose managed Auth FK otherwise retains that row with user_id SET NULL. It
checks only target existence, before initiation and again under the shared
account lock in begin, cleanup, and final Auth deletion. No SCIM records are
deleted. When the table exists, a conditional write guard serializes linking
with deletion and rejects new links/relinks while deletion is pending.
Unexpected schema shape or unavailable inspection fails closed.

This requires explicit review/authorization of the added managed-auth-table
trigger at deployment, and live confirmation that the trigger remains present
and enabled after Auth upgrades. SCIM enterprise provisioning ownership remains
out of scope; affected users need a separately reviewed lifecycle. This is not
a blanket erasure claim about provider logs, backups or diagnostic retention.
