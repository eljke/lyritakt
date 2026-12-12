import argparse
import getpass
import re
import sys
import time
import uuid

from yandex_music.ynison.client import YnisonClient
from yandex_music.ynison.utils import get_active_device, get_current_playable, get_current_progress_ms

HOST = re.compile(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+music\.yandex\.(?:ru|net)", re.ASCII)


class ReadOnlyProbe(YnisonClient):
    def _state_uri(self, redirect):
        if not HOST.fullmatch(redirect.host.lower()):
            raise ValueError("Unexpected Ynison host")
        return super()._state_uri(redirect)


def summarize(state, track_aliases, device_aliases):
    device = get_active_device(state)
    playable = get_current_playable(state)
    status = state.player_state.status
    device_alias = "-"
    if device:
        device_alias = device_aliases.setdefault(device.info.device_id, len(device_aliases) + 1)
    track_alias = "-"
    if playable:
        track_alias = track_aliases.setdefault(playable.playable_id, len(track_aliases) + 1)
    return (
        f"track={track_alias} | device={device_alias} | "
        f"type={device.info.type.name if device else '-'} | "
        f"position_ms={get_current_progress_ms(status) if playable and status.duration_ms > 0 else '-'} | "
        f"paused={status.paused if playable and status.duration_ms > 0 else '-'}"
    )


def main():
    parser = argparse.ArgumentParser(description="Сравнить активный плеер Ynison с iPhone")
    parser.add_argument("--seconds", type=int, default=45, choices=range(5, 301), metavar="5..300")
    args = parser.parse_args()
    token = getpass.getpass("Разрешённый OAuth-токен Яндекс Музыки: ").strip()
    if not token:
        parser.error("Нужен токен. См. инструкцию по авторизации")
    track_aliases = {}
    device_aliases = {}
    observer = ReadOnlyProbe(token, device_id=str(uuid.uuid4()), max_reconnect_attempts=0)
    print("Запустите трек на iPhone. Сравните паузу, перемотку, смену трека и устройства. Ctrl+C для выхода")
    with observer.session(timeout=12) as client:
        deadline = time.monotonic() + args.seconds
        while time.monotonic() < deadline:
            line = summarize(client.state, track_aliases, device_aliases)
            print(f"{time.strftime('%H:%M:%S')} | {line}", flush=True)
            time.sleep(2)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except Exception as error:
        print(f"Проверка прервана: {type(error).__name__}", file=sys.stderr)
        sys.exit(1)
