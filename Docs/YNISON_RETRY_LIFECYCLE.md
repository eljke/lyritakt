# 0.11.8 retry and lifecycle investigation

Field report (0.11.7): HTTP 503 / gRPC 14 / Ynison 500140000; only retained queue, no active device; journal cleared while waiting, then exported zero events. Manual marker succeeded. The server wait was not logged until after sleep, and background transitions were not recorded. Switching apps is a normal music-control workflow.

References:
- https://github.com/trudenboy/ma-provider-yandex-ynison/blob/HEAD/provider/reconnect_policy.py — separate go-away, retry ladder and transport failures; avoid reconnect during a server window.
- https://github.com/jrfrigat/YandexMusic/blob/HEAD/src/YandexMusic.Ynison/YnisonClient.Connection.cs — server ladder and transport recovery.
- https://github.com/deathnoragami/yandex-music-discord/blob/HEAD/src/playback.rs — preserve playback history across connections.
- https://developer.apple.com/documentation/uikit/about-the-background-execution-sequence — suspension is normal; no new background entitlement.
- https://developer.apple.com/documentation/coretransferable/filerepresentation — export a real text file.

Server wait is persisted as a wall-clock deadline, also protected by a monotonic deadline in process. Manual reconnect respects it. A 300-second local fallback applies to 500140000 without a server go-away; it is not a known server-specified duration. Log codes, go-away, retry metadata, app lifecycle, observer entry/exit, selection and waiting even after clearing logs. Preserve estimator across background transitions; require new frames to display state on return. Local device filters do not re-register. Quiet socket refresh is reduced to 120 seconds; freshness is still independent. Export a timestamped UTF-8 .txt using FileRepresentation. No new background permission, no playback commands. Logs remain in memory; temporary exports are protected and cleaned on later exports.

CI tests cover synthetic error and deadline behavior. Real account connectivity, device identity and physical play/pause remain unverified. If a server window is active, wait rather than switching identities or retrying repeatedly.


## Long go-away windows

For transient Ynison unavailability, the observer caps a server `go-away` delay at 60 seconds. This follows the recovery strategy documented by the `@dvxch/yandex-music` client: a long server window can otherwise leave a passive watcher inactive for an hour or more, even after the service recovers. The app performs at most one probe per cooldown interval; it still respects the server backoff ladder and does not reconnect continuously. Authentication failures and device displacement remain terminal.
