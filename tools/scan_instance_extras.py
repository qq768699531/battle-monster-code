import io
import os
import re
import sys

NODE_RE = re.compile(r'^\[node name="(?P<name>[^"]+)"(?P<body>[^\]]*)\]$')


def parse_scene(path):
    text = io.open(path, "rb").read().decode("utf-8")
    nodes = {}
    editable = set()
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("[editable path="):
            editable.add(line[len("[editable path=\""):-2])
            continue
        match = NODE_RE.match(line)
        if not match:
            continue
        name = match.group("name")
        body = match.group("body")
        parent_match = re.search(r'parent="([^"]*)"', body)
        parent = parent_match.group(1) if parent_match else ""
        node_path = name if parent in ("", ".") else parent + "/" + name
        nodes[node_path] = {
            "instance": "instance=" in body,
            "parent": parent,
        }
    required = set()
    for node_path, info in nodes.items():
        parent = info["parent"]
        if not parent:
            continue
        parts = parent.split("/")
        for index in range(len(parts), 0, -1):
            ancestor = "/".join(parts[:index])
            if ancestor in nodes and nodes[ancestor]["instance"]:
                required.add(ancestor)
    return text, nodes, required, editable


def main():
    apply = "--apply" in sys.argv
    scenes = []
    for root, _dirs, files in os.walk("."):
        if ".godot" in root or root.startswith(".tmp"):
            continue
        for file_name in files:
            if file_name.endswith(".tscn"):
                scenes.append(os.path.join(root, file_name))
    scenes.sort()
    changed = 0
    added = 0
    for path in scenes:
        text, _nodes, required, editable = parse_scene(path)
        missing = sorted(required - editable)
        if not missing:
            continue
        eol = "\r\n" if "\r\n" in text else "\n"
        print(("APPLY " if apply else "PLAN  ") + path, "->", ", ".join(missing))
        if apply:
            body = text.rstrip("\r\n")
            body += eol + eol.join('[editable path="%s"]' % item for item in missing) + eol
            io.open(path, "wb").write(body.encode("utf-8"))
        changed += 1
        added += len(missing)
    print(("applied" if apply else "would change"), changed, "scenes,", added, "editable entries")


if __name__ == "__main__":
    main()
