# 0.11.7: passive observer investigation

Field report: no active ID, zero online iOS devices, retained queue, raw paused flag true, unknown status and queue authors, generic server rejection. Safari pause updates position; resume does not update the displayed state. No raw frame was captured; exact server cause remains unverified.

References:
- https://github.com/deathnoragami/yandex-music-discord/blob/main/src/playback.rs — passive paused flag, timing, same-position resume, elapsed-position pause, duplicate/version detection.
- https://github.com/deathnoragami/yandex-music-discord/blob/main/src/model.rs — status author vs queue author and active-device authority.
- https://github.com/FozerG/WinYandexMusicRPC/blob/main/ymrpc/ynison.py — polls snapshots and corrects pause using Windows local media sessions (not available for arbitrary third-party apps on iOS).
- https://github.com/payzik/YandexMusicRPC/blob/main/main.py — read-only mobile watcher; README claims phone support.
- https://github.com/trudenboy/ma-provider-yandex-ynison/blob/HEAD/docs/research/2026-09-01-live-ynison-official-client.md — real official Android observation: partial updates, disconnect sentinel, retained queue, passive visibility limitations.
- https://github.com/jrfrigat/YandexMusic/blob/main/src/YandexMusic.Ynison/YnisonServerErrors.cs — structured server errors and backoff.

WEB profile restored by default with mobile comparison switch. Accumulate partial blocks, clear ownership on server disconnect, ignore our own registration status/queue independently, preserve estimator across transient reconnect, classify authoritative vs inferred vs unknown, recognize resume from distinct same-position events and pause from elapsed-position events. Server errors retain numeric codes and retry guidance. Bounded local diagnostic journal exports only pseudonymous device/track aliases, fixed frame shape, numeric metadata and decisions; no token, titles, raw JSON or tickets. It is not persisted or sent automatically.

Known limits: if the official mobile app never publishes events to this session, a passive client cannot reconstruct real playback. Estimation can confuse a seek with resume; never activate or commandeer playback to get state. No claim of device identity when the iPhone is offline and authors are unknown. Test on actual iOS device and Safari separately; mark test start and share journal after play/pause/resume/seek/track switch. Compare profiles. CI is synthetic and cannot prove live playback.
