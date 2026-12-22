"""Run the GUT suites referenced by execution.tsv against a temporary service."""
import csv
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading

import check

PROJECT = check.ROOT.parents[1]


def main():
    check.check_execution(check.cases(None))
    with (check.ROOT / "execution.tsv").open(encoding="utf-8-sig", newline="") as source:
        suites = {Path(row[1]).stem for row in csv.reader(source, delimiter="\t")
                  if row[1].endswith(".gd")}
    sys.path.insert(0, str(PROJECT / "tools/service"))
    from server import Service, ServiceServer

    with tempfile.TemporaryDirectory(prefix="bm-gut-") as folder:
        with ServiceServer(("127.0.0.1", 0), Service(Path(folder))) as service:
            thread = threading.Thread(target=service.serve_forever, daemon=True)
            thread.start()
            try:
                env = dict(os.environ, BM_TEST_SERVICE_URL=f"http://127.0.0.1:{service.server_port}/api/v1")
                # 剧情测试要求从场景默认的全局消息栈开始，避免沿用前一组的战斗坐标。
                story = suites & {"test_story", "test_wild_encounters"}
                for group in (suites - story, story):
                    if group:
                        subprocess.run(["powershell", "-NoProfile", "-File", "tests/run_tests.ps1",
                                        "-Tests", ",".join(sorted(group)), "-NativeLogic", "-TimeoutSec", "500"],
                                       cwd=PROJECT, env=env, check=True)
            finally:
                service.shutdown()
                thread.join()


if __name__ == "__main__":
    main()
