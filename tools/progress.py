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
