# Ynison mobile compatibility (0.11.6)

The 0.11.5 prerelease used an anonymous WEB observer and depended on an account-wide fallback when the source was unknown. That does not establish that the iOS player is really paused. Ynison is private and its state visibility may depend on the registered app identity.

References reviewed:
- https://github.com/thedvxch/yandex-music/blob/main/src/ynison/messages.ts — mobile identity, consistent header/body, inactive controller registration.
- https://github.com/thedvxch/yandex-music/blob/main/src/ynison/client.ts — JSON aliases and status version.
- https://github.com/MarshalX/yandex-music-api/blob/main/yandex_music/ynison/models/ynison_state.py — protobuf device types and status.
- https://github.com/payzik/YandexMusicRPC/blob/main/main.py — read-only mobile watcher, stable observer ID and monotonic progress.

Changes: a mobile-compatible identity (Android protocol profile, not an actual Android player), stable per-install observer ID, rejection of own registration echoes, conservative iOS fallback for a sole online player or a known queue author when status comes from a remote-only controller. Missing frame time falls back to local receipt time. Real pause flags remain meaningful; motion inference still requires a changed status timestamp and compatible progress.

The protocol profile is an empirical compatibility change, not proof of live iOS support. No playback commands, new credential scopes, or raw frames are uploaded. 

## Real-device acceptance (not covered by simulator CI)
1. Use the same account, online playback, official iOS app only; close Safari. With "Любое устройство" OFF, start a track. Check the actual title and advancing position.
2. Pause for 10 seconds, resume, seek 30 seconds, skip, and repeat. Check lyrics follow; true pauses freeze.
3. Enable "Любое устройство"; repeat from iOS, Safari, and a second device if available. Disable it while Safari plays: it must not be reported as iPhone.
4. Switch away and back, lock/unlock, reconnect, and observe a full song. Check that the observer does not take playback over or send commands.
5. If it fails, collect the in-app Ynison summary (profile, device count, author, timestamps, position and pause), omitting any private titles. Do not share token or raw redirect ticket. Compare with the official client's remote-device view and the read-only diagnostics script.

A synthetic fixture is not real-account evidence. Do not mark the two reported bugs resolved until steps 1–3 pass on an actual iPhone.
