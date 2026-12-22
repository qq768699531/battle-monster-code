"""N038: compatibility ranking rules, independent of the original server."""
from pathlib import Path
import tempfile
import unittest

from server import Service, ServiceError


class NativeRankTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.service = Service(self.root)
        self.tokens = {}
        for name in ("alice", "bravo", "charlie"):
            self.login(name, "register")
            team = [{"species": 1, "level": 5, "nativeArguments": [1, 5, 0, -1, 0]}]
            self.request("PUT", "/battles/team", name, {"team": team})

    def login(self, name, action="login"):
        _, response = self.service.request("POST", "/auth/" + action,
                                           {"username": name, "password": "safe-test-pass"}, None)
        self.tokens[name] = response["token"]

    def request(self, method, path, name, body=None, key=None):
        return self.service.request(method, path, body or {}, self.tokens[name],
                                    idempotency_key=key, expected_service_id=self.service.state["service_id"])[1]

    def play(self, key, result):
        path = "/battles/encounters/" + key
        self.request("PUT", path, "charlie", {"username": "charlie", "mode": "ranked",
                                              "opponent": "alice"}, key)
        return self.submit(key, result)

    def submit(self, key, result):
        return self.request("POST", "/battles/encounters/" + key, "charlie",
                            {"username": "charlie", "result": result}, key)["encounter"]

    def records(self, name):
        return self.request("GET", "/battles/records", name)

    def test_native_rank_movement_and_replay(self):
        win = self.play("a" * 32, "win")
        self.assertEqual(win["ranking"], {
            "own": {"rank_before": 3, "rank_after": 1, "rank_delta": 2},
            "opponent": {"rank_before": 1, "rank_after": 3, "rank_delta": -2},
        })
        for name, side, change in [("charlie", "own", 16), ("alice", "opponent", -16)]:
            record = self.records(name)
            self.assertEqual(record["rating"], 1000 + change)
            self.assertEqual(record["rank_change"], change)
            self.assertEqual(record["rank_delta"], win["ranking"][side]["rank_delta"])
            self.assertEqual(record["rank"], win["ranking"][side]["rank_after"])
            for field, value in win["ranking"][side].items():
                self.assertEqual(record["log"][0][field], value)
        loss = self.play("b" * 32, "loss")
        self.assertEqual(loss["ranking"]["own"], {"rank_before": 1, "rank_after": 3, "rank_delta": -2})
        self.assertEqual(loss["ranking"]["opponent"], {"rank_before": 3, "rank_after": 1, "rank_delta": 2})
        before = {name: self.records(name) for name in self.tokens}
        self.assertEqual([before[name]["rating"] for name in ("alice", "bravo", "charlie")], [1001, 1000, 999])
        self.service = Service(self.root)
        for name in self.tokens:
            self.login(name)
        self.assertEqual(self.submit("a" * 32, "win"), win)
        with self.assertRaises(ServiceError) as error:
            self.submit("a" * 32, "loss")
        self.assertEqual(error.exception.status, 409)
        self.assertEqual({name: self.records(name) for name in self.tokens}, before)

    def test_equal_rating_draw_keeps_ranks(self):
        draw = self.play("c" * 32, "draw")
        for side in ("own", "opponent"):
            self.assertEqual(draw["ranking"][side]["rank_delta"], 0)
        self.assertEqual(self.records("charlie")["rating"], 1000)
