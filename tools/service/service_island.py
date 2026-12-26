"""Island routes for the compatibility service."""

from __future__ import annotations

import copy
import json
from typing import Any
from urllib.parse import parse_qs, unquote, urlsplit
from service_common import (
    ISLAND_DEFAULTS, ISLAND_LEVEL_MAX, ISLAND_LOCAL_AWARD, ISLAND_LOCAL_WINS_MAX,
    ISLAND_MAP_FIRST, ISLAND_MAP_LAST, ISLAND_PROGRESS_MAX,
    MAX_ISLAND_FAVORITES, MAX_ISLAND_LOG, ServiceError, _now, _object, _valid_island_id,
)

class IslandRoutes:
    def _claim_island_box(self, raw_id: str, body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        island_id, target = self._island_target(raw_id)
        island = self._island(target)
        map_id, day = body.get("map"), body.get("day")
        if type(map_id) is not int or not ISLAND_MAP_FIRST <= map_id <= ISLAND_MAP_LAST:
            raise ServiceError(400, "invalid_island_map", "map must be an island map number (97-121).")
        if type(day) is not int or day < 0:
            raise ServiceError(400, "invalid_island_day", "day must be a nonnegative integer.")
        if day != island["box_day"]:
            raise ServiceError(409, "stale_island_day", "Island day changed before the box claim.")
        bit = 1 << (map_id - ISLAND_MAP_FIRST)
        if int(island["box_taken"]) & bit:
            raise ServiceError(409, "box_already_opened", "This box has already been opened.")
        island["box_taken"] = int(island["box_taken"]) | bit
        return 200, {"island_id": island_id, "map": map_id, "day": day,
                     "boxes": island["box_taken"]}

    @staticmethod
    def _island(user: dict[str, Any]) -> dict[str, Any]:
        """取账户的未知岛记录，顺便补齐旧数据文件缺的字段。"""
        island = user.setdefault("island", {})
        if not isinstance(island, dict):
            raise RuntimeError("Service data has an invalid island record.")
        for key, default in ISLAND_DEFAULTS.items():
            island.setdefault(key, copy.deepcopy(default))
        return island

    @staticmethod
    def _refresh_island_level(island: dict[str, Any]) -> None:
        points = island["standard_points"]
        snapshot = island["snapshot"]
        if points is None or not isinstance(snapshot, dict):
            return
        remaining, level = points, 1
        while level < ISLAND_LEVEL_MAX and remaining >= 20 * level:
            remaining -= 20 * level
            level += 1
        if points >= ISLAND_PROGRESS_MAX:
            remaining = 20 * ISLAND_LEVEL_MAX
        snapshot["level"] = level
        snapshot["experience"] = [remaining, 20 * level]

    def _settle_island_progress(self, user: dict[str, Any],
                                body: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        if not _valid_island_id(body.get("island_id")):
            raise ServiceError(400, "invalid_island_id", "Invalid island identifier.")
        island_id = body["island_id"]
        map_id = body.get("map")
        if type(map_id) is not int or not ISLAND_MAP_FIRST <= map_id <= ISLAND_MAP_LAST:
            raise ServiceError(400, "invalid_island_map", "Invalid island battle map.")
        island = self._island(user)
        if island["standard_points"] is None:
            raise ServiceError(409, "island_progress_uninitialized", "Island progress is not initialized.")
        award = 7
        if island_id == user["island_id"]:
            award = ISLAND_LOCAL_AWARD
        island["standard_points"] = min(ISLAND_PROGRESS_MAX, island["standard_points"] + award)
        self._refresh_island_level(island)
        return 200, {"island_id": island_id, "map": map_id, "award": award,
                     "standard_points": island["standard_points"]}

    def _find_by_island_id(self, island_id: str) -> dict[str, Any] | None:
        current = self.state["users"].get(island_id)
        if current is not None and current.get("save_id_account") and \
                current.get("island_id") == island_id:
            return current
        return next((user for user in self.state["users"].values()
                     if user.get("island_id") == island_id), None)

    def _island_target(self, raw_id: str) -> tuple[str, dict[str, Any]]:
        """按未知岛编号找人：返回值第一项就是编号本身（客户端只认编号，不认账户名）。"""
        island_id = unquote(raw_id)
        target = self._find_by_island_id(island_id)
        if target is None or self._island(target)["snapshot"] is None:
            raise ServiceError(404, "island_missing", "Island not found.")
        return island_id, target

    def _island_favorites(self, island: dict[str, Any]) -> list[dict[str, Any]]:
        result = []
        for island_id in island["favorites"]:
            target = self._find_by_island_id(island_id)
            if target is not None and self._island(target)["snapshot"] is not None:
                result.append(self._island_summary(island_id, target))
        return result

    @staticmethod
    def _validate_island_snapshot(snapshot: dict[str, Any]) -> None:
        """只校验客户端自报的等级进度；其余键按不透明负载保存。"""
        level = snapshot.get("level")
        if level is not None and (isinstance(level, bool) or not isinstance(level, int) or
                                  not 1 <= level <= ISLAND_LEVEL_MAX):
            raise ServiceError(400, "invalid_island",
                               f"level must be an integer from 1 to {ISLAND_LEVEL_MAX}.")
        experience = snapshot.get("experience")
        if experience is not None:
            valid = isinstance(experience, list) and len(experience) == 2 and \
                all(isinstance(value, int) and not isinstance(value, bool) and value >= 0
                    for value in experience) and experience[1] > 0
            if not valid:
                raise ServiceError(400, "invalid_island",
                                   "experience must be [current, threshold] nonnegative integers.")

    @staticmethod
    def _island_summary(island_id: str, user: dict[str, Any]) -> dict[str, Any]:
        island = user["island"]
        snapshot = {}
        if isinstance(island.get("snapshot"), dict):
            snapshot = island["snapshot"]
        level = snapshot.get("level")
        experience = snapshot.get("experience")
        if not isinstance(level, int) or isinstance(level, bool):
            level = None
        if not isinstance(experience, list) or len(experience) != 2:
            experience = None
        return {"id": island_id, "username": user["username"],
                "display_name": user["profile"]["display_name"],
                "likes": island["likes"], "visits": island["visits"],
                "my_visits": island["my_visits"],
                "level": level, "experience": experience}

    def _island_logs(self, island: dict[str, Any]) -> list[dict[str, Any]]:
        entries = []
        for history in ("log", "visited"):
            for entry in island[history]:
                target = self.state["users"].get(entry["username"])
                if target is None:
                    continue
                row = self._island_summary(str(target["island_id"]), target)
                row["at"] = entry["at"]
                entries.append(row)
        entries.sort(key=lambda entry: entry["at"], reverse=True)
        return entries[:MAX_ISLAND_LOG]

    def _request_island(
            self, method: str, route: str, body: dict[str, Any], username: str,
            user: dict[str, Any], params: dict[str, list[str]], parts: list[str],
            idempotency_key: str | None, expected_service_id: str | None
            ) -> tuple[int, dict[str, Any]] | None:
        island = self._island(user)

        if route == "/island" and method == "GET":
            return 200, {"id": user["island_id"], "username": username,
                         "display_name": user["profile"]["display_name"],
                         "snapshot": island["snapshot"], "likes": island["likes"],
                         "visits": island["visits"], "my_visits": island["my_visits"],
                         "favorites": len(island["favorites"]),
                         "boxes": island["box_taken"]}

        if route == "/island" and method == "PUT":
            snapshot = body.get("snapshot")
            supplied_points = body.get("standard_points")
            if supplied_points is not None and (type(supplied_points) is not int or
                    not 0 <= supplied_points <= ISLAND_PROGRESS_MAX):
                raise ServiceError(400, "invalid_island_progress", "Invalid standard progress.")
            local_wins = body.get("local_wins", 0)
            if type(local_wins) is not int or not 0 <= local_wins <= ISLAND_LOCAL_WINS_MAX or (
                    local_wins and (supplied_points is None or supplied_points < local_wins * ISLAND_LOCAL_AWARD)):
                raise ServiceError(400, "invalid_island_progress", "Invalid local win count.")
            day = None
            if snapshot is not None:
                _object(snapshot, "snapshot")
                if len(json.dumps(snapshot)) > 128_000:
                    raise ServiceError(400, "invalid_island",
                                       "snapshot must be an object under 128 KB.")
                self._validate_island_snapshot(snapshot)
                day = snapshot.get("day")
                if day is not None and (type(day) is not int or day < 0):
                    raise ServiceError(400, "invalid_island_day",
                                       "day must be a nonnegative integer.")
            old_day = island["box_day"]
            if day is not None and old_day is not None and day < old_day:
                raise ServiceError(409, "stale_island_day", "Island snapshot is from an earlier day.")
            # 岛屿宝箱位图（原生 `Map_boxGetData` 的 25 位）：客户端上传自己的，
            # 访问者开箱时由 `POST /islands/{id}/box` 改它，两边看的是同一份。
            if isinstance(body.get("boxes"), int) and not isinstance(body.get("boxes"), bool):
                if not 0 <= body["boxes"] < (1 << 25):
                    raise ServiceError(400, "invalid_island_boxes",
                                       "boxes must be a 25-bit integer.")
            # First upload already includes local wins. Later uploads add only
            # unseen wins, preserving online awards across retries and old saves.
            previous_wins = island["local_wins"]
            if island["standard_points"] is None and supplied_points is not None:
                island["standard_points"] = supplied_points
            elif island["standard_points"] is not None and local_wins > previous_wins:
                island["standard_points"] = min(
                    ISLAND_PROGRESS_MAX, island["standard_points"] + ISLAND_LOCAL_AWARD * (local_wins - previous_wins))
            if island["standard_points"] is not None:
                island["local_wins"] = max(previous_wins, local_wins)
            island["snapshot"] = snapshot
            self._refresh_island_level(island)
            if isinstance(body.get("boxes"), int) and not isinstance(body.get("boxes"), bool):
                if day is not None and old_day is not None and day > old_day:
                    island["box_taken"] = body["boxes"]
                else:
                    island["box_taken"] |= body["boxes"]
                if day is not None:
                    island["box_day"] = day
            self._persist()
            # 回执与 `GET /island` 同形：客户端发完自己的快照就能直接渲染信息卡。
            return 200, {"saved": True, "id": user["island_id"], "username": username,
                         "display_name": user["profile"]["display_name"],
                         "snapshot": island["snapshot"],
                         "standard_points": island["standard_points"],
                         "local_wins": island["local_wins"],
                         "likes": island["likes"], "visits": island["visits"],
                         "my_visits": island["my_visits"],
                         "favorites": len(island["favorites"])}

        if route == "/island/progress" and method == "POST":
            if idempotency_key is None:
                raise ServiceError(400, "invalid_transaction", "A progress transaction identifier is required.")
            status, receipt = self._transactional_mutation(
                username, method, route, body, idempotency_key, expected_service_id,
                "island_progress_transactions",
                lambda: self._settle_island_progress(user, body))
            if status == 200:
                receipt["result"]["standard_points"] = self._island(user)["standard_points"]
            return status, receipt

        if route == "/island/visits" and method == "GET":
            return 200, {"visits": island["visited"]}

        if route == "/island/logs" and method == "GET":
            # 我访问过与来访过的岛统一按时间倒序显示；客户端不用逐条查询公开资料。
            return 200, {"logs": self._island_logs(island)}

        if route == "/island/favorites" and method == "GET":
            return 200, {"favorites": self._island_favorites(island)}

        if route == "/island/favorites" and method == "POST":
            # 原生靠输入对方的电话号码加喜欢（`Net_favorite_1REQUEST`）；本地替身按
            # 服务端分配的 11 位未知岛编号找账户。
            island_id = body.get("id")
            if not _valid_island_id(island_id):
                raise ServiceError(400, "invalid_island_id",
                                   "id must be an 11-digit island number.")
            if island_id == user["island_id"]:
                raise ServiceError(400, "self_favorite",
                                   "You cannot favorite your own island.")
            target = self._find_by_island_id(island_id)
            if target is None or self._island(target)["snapshot"] is None:
                raise ServiceError(404, "island_missing", "Island not found.")
            if island_id in island["favorites"]:
                raise ServiceError(409, "already_favorite",
                                   "This island is already in the favorite list.")
            if len(island["favorites"]) >= MAX_ISLAND_FAVORITES:
                raise ServiceError(409, "favorite_limit",
                                   "The favorite list holds ten islands.")
            island["favorites"].append(island_id)
            self._persist()
            return 201, {"favorites": self._island_favorites(island)}

        if len(parts) == 3 and parts[0] == "island" and parts[1] == "favorites" and \
                method == "DELETE":
            island_id = unquote(parts[2])
            kept = [entry for entry in island["favorites"] if entry != island_id]
            if len(kept) == len(island["favorites"]):
                raise ServiceError(404, "favorite_missing",
                                   "This island is not in the favorite list.")
            island["favorites"] = kept
            self._persist()
            return 200, {"favorites": self._island_favorites(island)}

        if route == "/islands" and method == "GET":
            return 200, {"islands": [self._island_summary(entry["island_id"], entry)
                                     for name, entry in self.state["users"].items()
                                     if name != username and entry["island"]["snapshot"] is not None]}

        if len(parts) == 2 and parts[0] == "islands" and method == "GET":
            # 只读资料：不计数、不写日志（原生 `Net_unknown_3REQUEST(id, 0, 0)`）。
            island_id, target = self._island_target(parts[1])
            return 200, {"island": self._island_summary(island_id, target),
                         "snapshot": target["island"]["snapshot"],
                         "boxes": self._island(target)["box_taken"],
                         "liked": username in self._island(target)["liked_by"],
                         "favorite": island_id in island["favorites"]}

        if len(parts) == 3 and parts[0] == "islands" and parts[2] == "box-claim" and \
                method == "POST":
            if idempotency_key is None:
                raise ServiceError(400, "invalid_transaction", "A box transaction identifier is required.")
            return self._transactional_mutation(
                username, method, route, body, idempotency_key, expected_service_id,
                "island_box_transactions", lambda: self._claim_island_box(parts[1], body))

        if len(parts) == 3 and parts[0] == "islands" and parts[2] == "box" and \
                method == "POST":
            # 原生包 293（`Net_boxStateREQUEST`）：在别人岛上开箱后上报，改的是岛主的位图。
            island_id, target = self._island_target(parts[1])
            taken = self._island(target)
            map_id = body.get("map")
            if isinstance(map_id, bool) or not isinstance(map_id, int) or \
                    not ISLAND_MAP_FIRST <= map_id <= ISLAND_MAP_LAST:
                raise ServiceError(400, "invalid_island_map",
                                   "map must be an island map number (97-121).")
            day = body.get("day")
            if day is not None and (type(day) is not int or day < 0):
                raise ServiceError(400, "invalid_island_day",
                                   "day must be a nonnegative integer.")
            if day is not None and day != taken["box_day"]:
                raise ServiceError(409, "stale_island_day", "Island day changed before the box update.")
            taken["box_taken"] = int(taken["box_taken"]) | (1 << (map_id - ISLAND_MAP_FIRST))
            self._persist()
            return 200, {"boxes": taken["box_taken"]}

        if len(parts) == 3 and parts[0] == "islands" and parts[2] == "visit" and \
                method == "POST":
            # 进入某人的未知岛（原生 `Net_unknown_3REQUEST(id, 0, 1)`）：两边计数、记两边日志。
            island_id, target = self._island_target(parts[1])
            visiting = self._island(target)
            if island_id == user["island_id"]:
                return 200, {"island": self._island_summary(island_id, target),
                             "snapshot": target["island"]["snapshot"],
                             "boxes": visiting["box_taken"], "self": True,
                             "service_id": self.state["service_id"]}
            now = _now()
            visiting["visits"] += 1
            visiting["visited"] = (visiting["visited"] + [{"username": username, "at": now}]) \
                [-MAX_ISLAND_LOG:]
            island["my_visits"] += 1
            owner = str(target["username"])
            island["log"] = (island["log"] + [{"username": owner, "at": now}]) \
                [-MAX_ISLAND_LOG:]
            self._persist()
            return 200, {"island": self._island_summary(island_id, target),
                         "snapshot": target["island"]["snapshot"],
                         "boxes": visiting["box_taken"],
                         "my_visits": island["my_visits"],
                         "service_id": self.state["service_id"]}

        if len(parts) == 3 and parts[0] == "islands" and parts[2] == "like" and method == "POST":
            island_id, target = self._island_target(parts[1])
            liking = self._island(target)
            if island_id == user["island_id"]:
                raise ServiceError(400, "self_like", "You cannot like your own island.")
            if username in liking["liked_by"]:
                raise ServiceError(409, "already_liked", "You already liked this island.")
            liking["liked_by"].append(username)
            liking["likes"] += 1
            self._persist()
            return 200, {"likes": liking["likes"]}
        return None
