import argparse
import getpass
import json
import logging
import os
import re
import sys
import time
import uuid
import warnings

import requests

from yandex_music.ynison.client import YnisonClient
from yandex_music.ynison.models.ynison_state import DeviceType
from yandex_music.ynison.utils import get_active_device, get_current_playable, get_current_progress_ms

HOST = re.compile(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+music\.yandex\.(?:ru|net)", re.ASCII)


class ReadOnlyProbe(YnisonClient):
    stage = "redirect"

    def _parse_redirect_frame(self, message):
        response = super()._parse_redirect_frame(message)
        print("Ynison redirect: OK", flush=True)
        return response

    def _state_uri(self, redirect):
        if not HOST.fullmatch(redirect.host.lower()):
            raise ValueError("Unexpected Ynison host")
        self.stage = "state"
        return super()._state_uri(redirect)


def summarize(state, track_aliases, device_aliases):
    device = get_active_device(state)
    queued = get_current_playable(state)
    playable = queued if device else None
    ios_devices = [item for item in state.devices if item.info.type == DeviceType.IOS]
    online_ios = sum(not item.is_offline for item in ios_devices)
    status = state.player_state.status
    device_alias = "-"
    if device:
        device_alias = device_aliases.setdefault(device.info.device_id, len(device_aliases) + 1)
    track_alias = "-"
    if playable:
        track_alias = track_aliases.setdefault(playable.playable_id, len(track_aliases) + 1)
    return (
        f"track={track_alias} | device={device_alias} | "
        f"type={device.info.type.name if device else '-'} | ios={len(ios_devices)}/{online_ios} | "
        f"devices={len(state.devices)} | active_id={bool(state.active_device_id_optional)} | "
        f"queue={len(state.player_state.player_queue.playable_list)} | queued_item={queued is not None} | "
        f"duration_known={status.duration_ms > 0} | "
        f"position_ms={get_current_progress_ms(status) if playable and status.duration_ms > 0 else '-'} | "
        f"paused={status.paused if playable and status.duration_ms > 0 else '-'}"
    )


def check_music_account(token, direct):
    try:
        with requests.Session() as session:
            session.trust_env = not direct
            with session.get(
                "https://api.music.yandex.net/account/status",
                headers={"Authorization": f"OAuth {token}"}, timeout=10,
                allow_redirects=False, stream=True,
            ) as response:
                account = False
                if response.status_code == 200:
                    raw = response.raw.read(262_144, decode_content=True)
                    if len(raw) < 262_144:
                        result = json.loads(raw).get("result", {})
                        account = bool((result.get("account") or {}).get("uid"))
                print(f"Music API: HTTP {response.status_code}, account={'yes' if account else 'no'}", flush=True)
    except (requests.RequestException, OSError, ValueError, AttributeError) as error:
        print(f"Music API: {type(error).__name__}", file=sys.stderr)


def report_failure(stage, error):
    codes = []
    for key in ("http_code", "grpc_code"):
        value = getattr(error, key, None)
        if type(value) is int:
            codes.append(f"{key}={value}")
    summary = " ".join([type(error).__name__, *codes])
    print(f"Ynison {stage}: {summary}", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description="Сравнить активный плеер Ynison с iPhone")
    parser.add_argument("--seconds", type=int, default=45, choices=range(5, 301), metavar="5..300")
    parser.add_argument("--direct", action="store_true", help="Не использовать прокси для этой проверки")
    args = parser.parse_args()
    logging.disable(logging.CRITICAL)
    if args.direct:
        os.environ["NO_PROXY"] = "*"
    warnings.filterwarnings("error", category=getpass.GetPassWarning)
    token = getpass.getpass("Разрешённый OAuth-токен Яндекс Музыки: ").strip()
    if not token:
        parser.error("Нужен токен. См. инструкцию по авторизации")
    check_music_account(token, args.direct)
    track_aliases = {}
    device_aliases = {}
    observer = ReadOnlyProbe(token, device_id=str(uuid.uuid4()), max_reconnect_attempts=0)
    print("Запустите трек на iPhone. Сравните паузу, перемотку, смену трека и устройства. Ctrl+C для выхода")
    try:
        with observer.session(timeout=12) as client:
            print("Ynison state: OK. Устройства iOS показаны как всего/онлайн.", flush=True)
            deadline = time.monotonic() + args.seconds
            while time.monotonic() < deadline:
                line = summarize(client.state, track_aliases, device_aliases)
                print(f"{time.strftime('%H:%M:%S')} | {line}", flush=True)
                time.sleep(2)
    except Exception as error:
        report_failure(observer.stage, error)
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except Exception as error:
        print(f"Проверка прервана: {type(error).__name__}", file=sys.stderr)
        sys.exit(1)
