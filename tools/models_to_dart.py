"""Writes the list of AI models that the app shows before a server is connected, from backend/models.json."""
import json, os
here = os.path.dirname(os.path.abspath(__file__))
j = json.load(open(f"{here}/../backend/models.json"))
q = lambda s: "'" + s.replace("\\", "\\\\").replace("'", "\\'").replace("$", "\\$") + "'"
out = ["// Made by tools/models_to_dart.py from backend/models.json. Do not edit.", "part of 'server.dart';", "", f"const kModelsChecked = {q(j['checked'])};", "",
       "/// What can be chosen, shown before a server is connected. The server's own list takes its place.", "const kModels = ["]
for m in j["models"]:
    more = "".join(f", {k}: true" for k in ("locked", "still", "character") if m.get(k))
    out.append(f"  AiModel({q(m['id'])}, {q(m['kind'])}, {'true' if m['tier'] == 'free' else 'false'}, {q(m['name'])}, {q(m['company'])}, {q(m['unit'])}, {m['usd'] if m['usd'] is not None else 'null'},\n      {q(m['note'])}{more}),")
open(f"{here}/../mobile/lib/core/models.g.dart", "w").write("\n".join(out) + "\n];\n")
