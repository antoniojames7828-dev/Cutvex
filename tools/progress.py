"""Rewrites PROGRESS.md from the table below and PLAN.md's feature names. Run after changing a status."""
import re, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
D, P, N, W = "Done", "Partly done", "Not done", "Not done (waiting for you)"
STATUS = eval((root / "tools/status.txt").read_text())
plan = (root / "PLAN.md").read_text()
names = {int(a): b for a, b in re.findall(r"^(\d+)\. (.+)$", plan.split("## 6.")[1].split("## 7.")[0], re.M)}
phases = {}
def nums(s):
    out = []
    for a, b in re.findall(r"(\d+)(?:-(\d+))?", s): out += range(int(a), int(b or a) + 1)
    return out
for n, line in re.findall(r"\*\*Phase (\d):[^*]*\*\* features? ([^(\n]+)", plan):
    for f in nums(line): phases[f] = int(n)
rows, count = [], {}
for i in range(1, 101):
    s, note = STATUS.get(i, (N, ""))
    count[s] = count.get(s, 0) + 1
    rows.append(f"| {i} | {names[i]} | {phases.get(i, '')} | {s} | {note} |")
head = (root / "tools/progress_head.md").read_text()
summary = ", ".join(f"{k}: {v}" for k, v in count.items())
(root / "PROGRESS.md").write_text(f"{head}\n**Totals:** {summary}\n\n| # | Feature | Phase | Status | Notes |\n|---|---|---|---|---|\n" + "\n".join(rows) + "\n")
print(summary, "missing phase:", [i for i in range(1, 101) if i not in phases])

# The same list for the app: one entry for each tool, so that a tool can be locked or changed in one place.
groups = {}
for title, body in re.findall(r"^(?:### )?Category \d+: ([^\n(]+?) \(\d+\)\s*\n(.*?)(?=^(?:### )?Category \d+:|^---|\Z)", plan.split("## 6.")[1].split("## 7.")[0], re.M | re.S):
    for n in re.findall(r"^(\d+)\. ", body, re.M): groups[int(n)] = title
state = {D: "ready", P: "partly", W: "server", N: "planned"}
def plain(s): return s.replace("`", "").replace("clip|clip", "clip to clip").replace("$", "").replace("'", "\\'").replace("\\\\'", "\\'")
lines = [f"  Feature({i}, '{plain(names[i])}', '{plain(groups[i])}', FeatureState.{state[STATUS.get(i, (N, ''))[0]]})," for i in range(1, 101)]
(root / "mobile/lib/core/features.dart").write_text("""// Written by tools/progress.py from PLAN.md and tools/status.txt. Change those, not this file.

enum FeatureState { ready, partly, server, planned }

/// One of the 100 tools. Nothing is locked now; a tool is locked by setting [isLocked] here, without touching its code.
class Feature {
  final int id;
  final String name, group;
  final FeatureState state;
  final bool isLocked;
  const Feature(this.id, this.name, this.group, this.state, {this.isLocked = false});

  static Feature of(int id) => kFeatures[id - 1];
}

/// The buttons of the editor and the tool behind each of them.
const kButtonFeature = {
  'Split': 5, 'Audio': 83, 'Text': 76, 'Overlay': 4, 'Mask': 69, 'Keyframe': 38, 'Remove BG': 45, 'Captions': 73, 'Effects': 55, 'Filters': 55,
  'Stickers': 79, 'Adjust all': 64, 'Aspect ratio': 65, 'Draw': 81, 'Add media': 3, 'Delete': 8, 'Edit text': 76, 'Opacity': 72, 'Blend': 68, 'Crop': 67,
  'Speed': 35, 'Sound': 92, 'Adjust': 56, 'Motion': 40, 'Smart': 43, 'Copy': 11, 'Paste': 11, 'Duplicate': 11, 'Reverse': 10, 'Freeze': 9,
  'Extract audio': 84, 'Close gaps': 8, 'Templates': 78, 'Edit texts': 78,
};

const kFeatures = [
""" + "\n".join(lines) + "\n];\n")
