import unittest

from yandex_music.ynison.models.ynison_state import PutYnisonStateResponse

from ynison_check import summarize


class DeviceDiagnosticsTests(unittest.TestCase):
    def test_idle_iphone_is_counted_without_an_active_track(self):
        state = PutYnisonStateResponse().from_dict({
            "devices": [{"info": {"device_id": "iphone-fixture", "type": "IOS"}, "is_offline": True}],
            "player_state": {
                "player_queue": {"playable_list": [{"playable_id": "fixture"}]},
                "status": {"paused": True, "duration_ms": "90000"},
            },
        })

        report = summarize(state, {}, {})

        self.assertIn("ios=1/0", report)
        self.assertIn("track=-", report)
        self.assertNotIn("iphone-fixture", report)


if __name__ == "__main__":
    unittest.main()
