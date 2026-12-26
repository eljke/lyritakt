import unittest

from yandex_music.ynison.models.ynison_state import PutYnisonStateResponse

from ynison_check import summarize, summarize_status_origin


class DeviceDiagnosticsTests(unittest.TestCase):
    def test_reports_last_status_owner_without_marking_it_active(self):
        state = PutYnisonStateResponse().from_dict({
            "timestamp_ms": "1700000009000",
            "devices": [{"info": {"device_id": "iphone-fixture", "type": "IOS"}, "is_offline": True}],
            "player_state": {
                "player_queue": {"playable_list": [{"playable_id": "fixture"}]},
                "status": {
                    "paused": True, "duration_ms": "90000", "progress_ms": "1234",
                    "version": {"device_id": "iphone-fixture", "timestamp_ms": "1700000005000"},
                },
            },
        })

        report = summarize_status_origin(state)

        self.assertIn("owner=IOS", report)
        self.assertIn("owner_online=False", report)
        self.assertIn("status_age_ms=4000", report)
        self.assertIn("queue_track=True", report)
        self.assertIn("raw_position_ms=1234", report)
        self.assertIn("paused=True", report)
        self.assertNotIn("iphone-fixture", report)
        self.assertIn("track=-", summarize(state, {}, {}))

    def test_reports_missing_owner_and_timestamp_as_unknown(self):
        report = summarize_status_origin(PutYnisonStateResponse())
        self.assertIn("owner=-", report)
        self.assertIn("status_age_ms=-", report)
        self.assertIn("raw_position_ms=-", report)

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
