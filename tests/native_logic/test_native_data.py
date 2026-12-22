"""Read-only checks against the sibling original asset dump."""
import json
import struct
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT.parent / "battle-monster-decompile/native-assets"


@unittest.skipUnless(ASSETS.is_dir(), "original assets unavailable")
class NativeData(unittest.TestCase):
    def test_item_group_counts(self):
        counts = {"attr": 8, "basic": 10, "food": 38, "guild": 98,
                  "mon": 132, "skill": 168, "stts": 132}
        for name, count in counts.items():
            with self.subTest(table=name):
                table = (ASSETS / "common" / f"item_{name}.dat").read_bytes()
                self.assertEqual(table[0], count)
                for offset in struct.unpack_from(f"<{count}I", table, 1):
                    self.assertLess(offset + table[offset] + 1, len(table))

    def test_all_quest_records(self):
        # Qst_datGET:7–23. The two packed fields use two high and six low bits.
        raw = (ASSETS / "qst/qstlist.sub").read_bytes()
        count, = struct.unpack_from("<I", raw)
        seen = set()
        for offset in struct.unpack_from(f"<{count}I", raw, 4):
            npc, size = struct.unpack_from("<BH", raw, offset)
            for index in range(size):
                fields = struct.unpack_from("<10BHBII", raw, offset + 3 + 21 * index)
                key, guild, low, high, repeat, first, second, kind, target, amount, item, qty, gold, exp = fields
                self.assertNotIn(key, seen)
                seen.add(key)
                path = ROOT / "content/quests/quest_set" / f"q{key}" / "quest.tres"
                text = path.read_text(encoding="utf8")
                record, = json.loads(text.split("entries = Array[Dictionary](", 1)[1].split(")", 1)[0])
                with self.subTest(quest=key):
                    self.assertEqual(record, dict(id=key, npc=npc, guild_rank=guild, event_low=low,
                        event_high=high, repeatable=repeat, prereq_kind=first >> 6, prereq_quest=first & 63,
                        prereq2_kind=second >> 6, prereq2_quest=second & 63, goal_kind=kind,
                        goal_target=target, goal_count=amount, reward_item=item, reward_item_count=qty,
                        reward_money=gold, reward_experience=exp))
        self.assertEqual(seen, set(range(55)))


if __name__ == "__main__":
    unittest.main()
