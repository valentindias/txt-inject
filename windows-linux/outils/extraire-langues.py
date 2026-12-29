#!/usr/bin/env python3
"""Reprend les traductions de l'app Mac : tr("fr", "en", "pt", "es", "de", "it") → app/langues.json.
Clé = texte français ; les valeurs insérées deviennent {0}, {1}… dans l'ordre du français."""
import json, pathlib, re
ici = pathlib.Path(__file__).resolve().parent
def chaine(s, i):
    """Lit un littéral Swift à partir de son guillemet ; renvoie (morceaux, position suivante)."""
    o, i = [""], i + 1
    while s[i] != '"':
        if s[i] == "\\":
            if s[i + 1] == "(":
                p, j = 1, i + 2
                while p:
                    if s[j] == '"': _, j = chaine(s, j); continue
                    p += {"(": 1, ")": -1}.get(s[j], 0); j += 1
                o += [("expr", s[i + 2:j - 1]), ""]; i = j; continue
            if s[i + 1] == "u":
                j = s.index("}", i); o[-1] += chr(int(s[i + 3:j], 16)); i = j + 1; continue
            o[-1] += {"n": "\n", '"': '"', "\\": "\\"}[s[i + 1]]; i += 2; continue
        o[-1] += s[i]; i += 1
    return o, i + 1
d = {}
for f in sorted((ici / "../../App").glob("*.swift")):
    s = f.read_text()
    for m in re.finditer(r"\btr\(\s*(?=\")", s):
        i, a = m.end(), []
        while s[i] == '"':
            x, i = chaine(s, i); a.append(x)
            i = re.compile(r"\s*,?\s*").match(s, i).end()
        if len(a) != 6 or s[i] != ")": print("ignoré :", f.name, s[m.start():m.start() + 60]); continue
        rang = {}
        for x in a[0]:
            if isinstance(x, tuple): rang.setdefault(x[1], len(rang))
        t = ["".join(x if isinstance(x, str) else "{%d}" % rang[x[1]] for x in l) for l in a]
        if d.get(t[0], t[1:]) != t[1:]: print("deux traductions :", repr(t[0]), d[t[0]], t[1:])
        d.setdefault(t[0], t[1:])
(ici / "../app/langues.json").write_text(json.dumps(d, ensure_ascii=False, indent=0) + "\n")
print(len(d), "textes")
