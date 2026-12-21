"""一次性在线存档，与账户槽位备份分开存放。"""
from __future__ import annotations

import copy
import json
import re
from typing import Any

from service_common import ServiceError, _valid_island_id


class CloudRoutes:
    def _cloud_save(self, action: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        # 在 request 的锁和持久化回滚范围内执行。领取者写盘前可用同一凭据重试。
        ident, key = body.get("id"), body.get("key")
        if not _valid_island_id(ident) or not isinstance(key, str) or not re.fullmatch(r"[0-9a-f]{32}", key):
            raise ServiceError(400, "invalid_transfer", "Invalid save ID or transfer key.")
        saves = self.state.setdefault("cloud_saves", {})
        record = saves.get(ident)
        if action == "upload":
            data = body.get("data")
            if not isinstance(data, dict) or data.get("networkId") != ident or \
                    data.get("schema") != "battlemonster.native-chain" or data.get("version") != 1 or \
                    data.get("slot") not in (0, 1) or len(json.dumps(data)) > 512_000:
                raise ServiceError(400, "invalid_save", "Invalid save data.")
            if record and (record["upload"] == key or "data" in record):
                if record["upload"] != key or record.get("data") != data or record.get("claim"):
                    raise ServiceError(409, "save_conflict", "Transfer already exists or was claimed.")
            else:
                saves[ident] = {"upload": key, "data": copy.deepcopy(data)}
                self._persist()
        elif not record:
            raise ServiceError(404, "save_missing", "No pending save.")
        elif action == "claim":
            if "data" not in record:
                raise ServiceError(404, "save_missing", "No pending save.")
            if record.get("claim", key) != key:
                raise ServiceError(409, "save_claimed", "Another transfer is in progress.")
            if "claim" not in record:
                record["claim"] = key
                self._persist()
            return 200, {"id": ident, "key": key, "data": copy.deepcopy(record["data"])}
        elif action == "finish":
            if record.get("claim") != key:
                raise ServiceError(409, "wrong_claim", "Transfer does not match.")
            if "data" in record:
                del record["data"]
                self._persist()
        return 200, {"id": ident, "key": key, "action": action}
