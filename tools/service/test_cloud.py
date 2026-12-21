import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from service import Service, ServiceError


class CloudTest(unittest.TestCase):
    def test_move(self):
        with tempfile.TemporaryDirectory() as directory:
            service = Service(Path(directory))
            ident = "01012345678"
            data = {"networkId": ident, "slot": 1, "schema": "battlemonster.native-chain", "version": 1}

            def send(action, key, **extra):
                try:
                    return service.request("POST", "/api/v1/cloud/" + action,
                                           dict(id=ident, key=key * 32, **extra), None)
                except ServiceError as error:
                    return error.status, {}

            self.assertEqual(send("upload", "a", data=dict(data, networkId="bad"))[0], 400)
            for _ in range(2):
                self.assertEqual(send("upload", "a", data=data)[0], 200)
            self.assertEqual(send("upload", "b", data=data)[0], 409)
            self.assertEqual(service.state["users"], {})
            with ThreadPoolExecutor(2) as pool:
                results = list(pool.map(lambda k: send("claim", k), "cd"))
            self.assertEqual(sorted(r[0] for r in results), [200, 409])
            winner = next(r[1]["key"][0] for r in results if r[0] == 200)
            service = Service(Path(directory))
            self.assertEqual(send("finish", "e")[0], 409)
            self.assertEqual(send("claim", winner)[1]["data"], data)
            for _ in range(2):
                self.assertEqual(send("finish", winner)[0], 200)
            service = Service(Path(directory))
            self.assertEqual(send("claim", winner)[0], 404)
            self.assertEqual(send("upload", "a", data=data)[0], 409)
            self.assertEqual(send("upload", "f", data=data)[0], 200)
            self.assertEqual(send("finish", winner)[0], 409)
