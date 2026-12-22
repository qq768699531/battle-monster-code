"""Battle routes for the compatibility service."""

from __future__ import annotations

import copy
import re
import secrets
from typing import Any
from urllib.parse import parse_qs, unquote, urlsplit
from service_common import (
    BATTLE_MODE_GROUPS, BATTLE_RANKED_MODES, BATTLE_RATING_K_FACTOR, BATTLE_RATING_SCALE,
    MAX_BATTLE_RATING, ServiceError, _now, _valid_monster,
)

class BattleRoutes:
    def _battle_ranking(self) -> list[dict[str, Any]]:
        return sorted(self.state["users"].values(),
                      key=lambda entry: (-entry["battle"]["rating"], -entry["battle"]["wins"],
                                         entry["battle"]["losses"],
                                         entry["username"].casefold()))

    @staticmethod
    def _elo_rating_delta(rating: int, opponent_rating: int, result: str) -> int:
        # Native sends this signed value from its server; K=32 is the service rule.
        score = {"win": 1.0, "draw": 0.5, "loss": 0.0}.get(result)
        if score is None:
            raise ValueError(f"Unsupported Elo result: {result}")
        rating_gap = (opponent_rating - rating) / BATTLE_RATING_SCALE
        if rating_gap >= 0:
            odds = 10.0 ** -rating_gap
            expected = odds / (1.0 + odds)
        else:
            odds = 10.0 ** rating_gap
            expected = 1.0 / (1.0 + odds)
        return int(round(BATTLE_RATING_K_FACTOR * (score - expected)))

    @classmethod
    def _update_battle_ratings(
            cls, user: dict[str, Any], opponent: dict[str, Any], result: str) -> tuple[int, int]:
        user_battle = user["battle"]
        opponent_battle = opponent["battle"]
        user_rating = user_battle["rating"]
        opponent_rating = opponent_battle["rating"]
        change = cls._elo_rating_delta(user_rating, opponent_rating, result)
        if change > 0:
            change = min(change, opponent_rating, MAX_BATTLE_RATING - user_rating)
        elif change < 0:
            change = -min(-change, user_rating, MAX_BATTLE_RATING - opponent_rating)
        user_change = change
        opponent_change = -change
        user_battle["rating"] = user_rating + user_change
        opponent_battle["rating"] = opponent_rating + opponent_change
        user_battle["rank_change"] = user_change
        opponent_battle["rank_change"] = opponent_change
        return user_change, opponent_change

    @staticmethod
    def _empty_battle_mode_counts() -> dict[str, dict[str, int]]:
        return {mode: {"wins": 0, "losses": 0} for mode in ("ranked", "friendly", "offline")}

    @classmethod
    def _battle_mode_counts(cls, battle: dict[str, Any]) -> dict[str, Any] | None:
        if "mode_counts" in battle:
            return copy.deepcopy(battle["mode_counts"])
        if sum(battle[key] for key in ("wins", "losses", "draws")) != len(battle["log"]):
            return None
        counts = cls._empty_battle_mode_counts()
        for record in battle["log"]:
            if not isinstance(record, dict) or not isinstance(record.get("mode"), str) or \
                    record.get("result") not in ("win", "loss", "draw"):
                return None
            cls._add_battle_mode_count(counts, record["mode"], record["result"])
        return counts

    @staticmethod
    def _add_battle_mode_count(counts: dict[str, Any], mode: str, result: str) -> None:
        # Types 5, 6, 8 and 9 share the native ranked-result group.
        group = BATTLE_MODE_GROUPS.get(mode)
        if group is not None and result in ("win", "loss"):
            count_key = "losses"
            if result == "win":
                count_key = "wins"
            counts[group][count_key] += 1

    @classmethod
    def _record_battle(cls, user: dict[str, Any], result: str, mode: str, opponent: str = "") -> None:
        battle = user["battle"]
        counts = cls._battle_mode_counts(battle)
        if counts is not None:
            cls._add_battle_mode_count(counts, mode, result)
        battle["mode_counts"] = counts
        if result == "win":
            battle["wins"] += 1
        elif result == "loss":
            battle["losses"] += 1
        else:
            battle["draws"] += 1
        record = {"result": result, "mode": mode, "at": _now()}
        if opponent:
            record["opponent"] = opponent
        battle["log"].append(record)
        battle["log"] = battle["log"][-100:]

    def _request_battle(
            self, method: str, route: str, body: dict[str, Any], username: str,
            user: dict[str, Any], params: dict[str, list[str]], parts: list[str],
            idempotency_key: str | None, expected_service_id: str | None
            ) -> tuple[int, dict[str, Any]] | None:
        if route == "/battles/records" and method == "GET":
            ranking = self._battle_ranking()
            rank = next(index + 1 for index, entry in enumerate(ranking)
                        if entry["username"] == username)
            log = user["battle"]["log"]
            return 200, {"username": username, "rating": user["battle"]["rating"], "wins": user["battle"]["wins"],
                         "losses": user["battle"]["losses"], "draws": user["battle"]["draws"],
                         "rank": rank, "rank_change": user["battle"]["rank_change"],
                         "rank_delta": log[-1].get("rank_delta", 0) if log else 0,
                         "log": log,
                         "mode_counts": self._battle_mode_counts(user["battle"]),
                         "ranking_basis": "elo-rating"}

        if route == "/battles/opponents" and method == "GET":
            mode = params.get("mode", [""])[0]
            if mode not in ("quick", "ranked", "friendly", "challenge"):
                raise ServiceError(400, "invalid_mode", "Unsupported battle mode.")
            ranking = self._battle_ranking()
            own_rank = next(index + 1 for index, entry in enumerate(ranking)
                            if entry["username"] == username)
            indexed = list(enumerate(ranking, start=1))
            if mode in ("quick", "ranked"):
                start = max(1, own_rank - 5)
                indexed = indexed[start - 1:start - 1 + 10]
            elif mode == "challenge":
                start = max(1, own_rank - 30)
                indexed = indexed[start - 1:start - 1 + 35]
            else:
                indexed = [(rank, entry) for rank, entry in indexed
                           if entry["username"] in user["friends"]]
            return 200, {"entries": [
                {"username": entry["username"], "display_name": entry["profile"]["display_name"],
                 "rank": rank, "wins": entry["battle"]["wins"],
                 "losses": entry["battle"]["losses"], "rating": entry["battle"]["rating"],
                 "id": entry["island_id"]}
                for rank, entry in indexed if entry["username"] != username and
                isinstance(entry["battle"].get("team"), list) and entry["battle"]["team"]]}

        if route == "/battles/team" and method == "PUT":
            # Online_Basic_List_mKeyPressed submits the three party slots before
            # opening the battle zone. This is a local save-record substitute,
            # not the original packed wire format.
            team = body.get("team")
            if not isinstance(team, list) or len(team) > 3 or any(
                    not _valid_monster(member) or member["level"] == 0 for member in team):
                raise ServiceError(400, "invalid_battle_team", "Invalid battle team.")
            user["battle"]["team"] = copy.deepcopy(team)
            self._persist()
            return 200, {"registered": True}

        if len(parts) == 3 and parts[:2] == ["battles", "teams"] and method == "GET":
            owner = self.state["users"].get(unquote(parts[2]))
            if owner is None or "team" not in owner["battle"]:
                raise ServiceError(404, "battle_team_missing", "Battle team not registered.")
            ranking = self._battle_ranking()
            def summary(entry: dict[str, Any]) -> dict[str, Any]:
                return {"username": entry["username"],
                        "display_name": entry["profile"]["display_name"],
                        "rank": next(index + 1 for index, ranked in enumerate(ranking)
                                     if ranked["username"] == entry["username"]),
                        "wins": entry["battle"]["wins"], "losses": entry["battle"]["losses"],
                        "id": entry["island_id"],
                        "team": copy.deepcopy(entry["battle"].get("team", []))}
            return 200, {"username": owner["username"],
                         "team": copy.deepcopy(owner["battle"]["team"]),
                         "opponent": summary(owner), "own": summary(user)}

        if len(parts) == 3 and parts[:2] == ["battles", "encounters"]:
            encounter_id = parts[2]
            if not re.fullmatch(r"[0-9a-f]{32}", encounter_id):
                raise ServiceError(400, "invalid_encounter", "Invalid encounter identifier.")
            if idempotency_key != encounter_id or expected_service_id != self.state["service_id"]:
                raise ServiceError(409, "encounter_identity_mismatch",
                                   "Encounter identifier or service does not match.")
            if method in ("PUT", "POST") and body.get("username") != username:
                raise ServiceError(409, "encounter_account_mismatch",
                                   "Encounter account does not match the authenticated user.")
            def receipt(value: dict[str, Any]) -> dict[str, Any]:
                return {"service_id": self.state["service_id"], "username": username,
                        "encounter": copy.deepcopy(value)}
            encounters = user["battle"].get("encounters", {})
            if not isinstance(encounters, dict):
                raise ServiceError(409, "invalid_encounters", "Stored encounters are invalid.")
            encounter = encounters.get(encounter_id)
            if method == "PUT":
                mode, opponent_name = body.get("mode"), body.get("opponent")
                if mode not in ("quick", "ranked", "friendly", "challenge", "rematch") or \
                        not isinstance(opponent_name, str) or opponent_name == username:
                    raise ServiceError(400, "invalid_encounter", "Invalid mode or opponent.")
                if encounter is not None and \
                        (encounter["mode"] != mode or encounter["opponent"] != opponent_name):
                    raise ServiceError(409, "encounter_conflict",
                                       "Encounter identifier already used.")
                if encounter is not None:
                    return 200, receipt(encounter)
                opponent = self.state["users"].get(opponent_name)
                team = None
                if opponent is not None:
                    team = opponent["battle"].get("team")
                own_team = user["battle"].get("team")
                if not isinstance(own_team, list) or not own_team or \
                        not isinstance(team, list) or not team or \
                        len(own_team) > 3 or len(team) > 3 or \
                        any(not _valid_monster(member) or member["level"] == 0
                            for member in own_team + team):
                    raise ServiceError(404, "battle_team_missing", "Both players need a battle team.")
                encounter = {"id": encounter_id, "mode": mode, "opponent": opponent_name,
                             "team": copy.deepcopy(team), "own_team": copy.deepcopy(own_team),
                             "status": "active",
                             "created_at": _now()}
                encounters[encounter_id] = encounter
                user["battle"]["encounters"] = encounters
                self._persist()
                return 201, receipt(encounter)
            if encounter is None:
                raise ServiceError(404, "encounter_missing", "Battle encounter not found.")
            if method == "GET":
                return 200, receipt(encounter)
            if method == "POST":
                result = body.get("result")
                if result not in ("win", "loss", "draw"):
                    raise ServiceError(400, "invalid_result", "Invalid battle result.")
                if encounter["status"] == "complete" and encounter["result"] != result:
                    raise ServiceError(409, "result_conflict", "A different result was recorded.")
                if encounter["status"] == "complete":
                    return 200, receipt(encounter)
                if encounter["status"] != "active":
                    raise ServiceError(409, "invalid_encounter", "Stored encounter is invalid.")
                opponent_name = encounter["opponent"]
                opponent = self.state["users"].get(opponent_name)
                if opponent is None or opponent is user:
                    raise ServiceError(409, "opponent_missing",
                                       "Battle opponent is no longer available.")
                ranks = {entry["username"]: index + 1
                         for index, entry in enumerate(self._battle_ranking())}
                opponent_id = opponent["island_id"]
                encounter["result"] = result
                encounter["status"] = "complete"
                if encounter["mode"] in BATTLE_RANKED_MODES:
                    rank_change, opponent_rank_change = self._update_battle_ratings(
                        user, opponent, result)
                else:
                    rank_change, opponent_rank_change = 0, 0
                    user["battle"]["rank_change"] = 0
                    opponent["battle"]["rank_change"] = 0
                inverse_result = {"win": "loss", "loss": "win", "draw": "draw"}[result]
                self._record_battle(user, result, encounter["mode"], opponent_name)
                user["battle"]["log"][-1].update({
                    "rank": ranks[opponent_name], "id": opponent_id,
                    "rank_change": rank_change, "encounter": encounter_id})
                self._record_battle(opponent, inverse_result, encounter["mode"], username)
                opponent["battle"]["log"][-1].update({
                    "rank": ranks[username], "id": user["island_id"],
                    "rank_change": opponent_rank_change, "encounter": encounter_id})
                # rank_change is the legacy Elo delta. Freeze actual positions after
                # both records update the win/loss tie-breakers, including on replay.
                after = {entry["username"]: index + 1
                         for index, entry in enumerate(self._battle_ranking())}
                encounter["ranking"] = {}
                for side, player in (("own", user), ("opponent", opponent)):
                    name = player["username"]
                    movement = {"rank_before": ranks[name], "rank_after": after[name],
                                "rank_delta": ranks[name] - after[name]}
                    encounter["ranking"][side] = movement
                    player["battle"]["log"][-1].update(movement)
                self._persist()
                return 200, receipt(encounter)

        if route == "/battles/records" and method == "POST":
            # The server records only a result explicitly supplied by the game client.
            result = body.get("result")
            if result not in ["win", "loss", "draw"]:
                raise ServiceError(400, "invalid_result", "result must be win, loss, or draw.")
            self._record_battle(user, result, str(body.get("mode", "local"))[:24])
            self._persist()
            return 201, {"record": user["battle"]}

        if route == "/battles/matches" and method == "POST":
            mode = body.get("mode")
            if mode not in ["quick", "ranked", "friendly", "challenge"]:
                raise ServiceError(400, "invalid_mode", "Unsupported battle mode.")
            opponent = body.get("opponent")
            if mode in ["friendly", "challenge"]:
                if not isinstance(opponent, str) or opponent == username or \
                        opponent not in self.state["users"]:
                    raise ServiceError(404, "opponent_missing", "A different account is required.")
            else:
                opponents = [name for name in self.state["users"] if name != username]
                opponent = None
                if opponents:
                    opponent = sorted(opponents, key=str.casefold)[0]
            match = {"id": secrets.token_hex(8), "mode": mode}
            match["players"] = [username]
            if opponent:
                match["players"].append(opponent)
            match["status"] = "waiting"
            if opponent:
                match["status"] = "ready"
            match["created_at"] = _now()
            match["results"] = {}
            self.state["matches"].append(match)
            self._persist()
            return 201, {"match": match, "simulation": True}

        if route == "/battles/matches" and method == "GET":
            return 200, {"matches": [match for match in self.state["matches"]
                                     if username in match["players"]]}

        if len(parts) == 3 and parts[0] == "battles" and parts[1] == "matches":
            match = next((entry for entry in self.state["matches"]
                          if entry["id"] == parts[2]), None)
            if match is None or username not in match["players"]:
                raise ServiceError(404, "match_missing", "Match not found.")
            if method == "GET":
                return 200, {"match": match, "simulation": True}
            if method == "POST":
                result = body.get("result")
                if result not in ["win", "loss", "draw"]:
                    raise ServiceError(400, "invalid_result", "result must be win, loss, or draw.")
                if username in match["results"]:
                    raise ServiceError(409, "result_submitted", "A result was already submitted.")
                match["results"][username] = result
                self._record_battle(user, result, match["mode"])
                if len(match["players"]) == len(match["results"]):
                    match["status"] = "complete"
                self._persist()
                return 200, {"match": match, "simulation": True}

        if route == "/ranking" and method == "GET":
            ranking = [
                {"rank": index + 1, "username": entry["username"], "display_name": entry["profile"]["display_name"],
                 "rating": entry["battle"]["rating"], "wins": entry["battle"]["wins"],
                 "losses": entry["battle"]["losses"], "id": entry["island_id"]}
                for index, entry in enumerate(self._battle_ranking())]
            return 200, {"entries": ranking,
                         "own": copy.deepcopy(next(entry for entry in ranking if entry["username"] == username))}

        if route == "/friends" and method == "GET":
            return 200, {"friends": user["friends"]}

        if route == "/friends" and method == "POST":
            friend = body.get("username")
            if isinstance(friend, str) and friend not in self.state["users"]:
                friend = next((name for name, entry in self.state["users"].items()
                               if entry["island_id"] == friend), friend)
            if not isinstance(friend, str) or friend not in self.state["users"] or friend == username:
                raise ServiceError(404, "friend_missing", "A different account is required.")
            if friend in user["friends"]:
                raise ServiceError(409, "friend_exists", "This account is already on the list.")
            if len(user["friends"]) >= 10:
                raise ServiceError(409, "friend_limit", "The friend list is limited to 10 accounts.")
            user["friends"].append(friend)
            self._persist()
            return 201, {"friends": user["friends"], "friend": friend,
                         "id": self.state["users"][friend]["island_id"]}

        if len(parts) == 2 and parts[0] == "friends" and method == "DELETE":
            friend = unquote(parts[1])
            if friend not in user["friends"]:
                raise ServiceError(404, "friend_missing", "Friend not found.")
            user["friends"].remove(friend)
            self._persist()
            return 200, {"friends": user["friends"]}
        return None
