"""nominatim-api の SQLite 版の「place の点からどこまで離れてよいか」を、PostgreSQL 版と同じ値にする。

上流(5.3.3)では、PostgreSQL 版は階段状の値(reverse_place_diameter。町は 0.08 度)、
SQLite 版は式 14.0 * exp(-0.2 * rank) - 0.03(町は 0.35 度)で、SQLite 版のほうが遠くの町まで答える。
公開サーバー(PostgreSQL)と同じ答えにするため、距離の判定だけを階段状の値に書き換える。
前もって作る表 placex_place_node_areas は広いままでよい(候補を多めに拾うだけで、判定はここで絞る)。
使い方: python3 patch-reverse-distance.py   (イメージを作るときに 1 回)
"""
import importlib.util
import os

# パッケージを import すると libpq を探しにいくので、場所だけを調べてファイルを直接書き換える。
PATH = os.path.join(os.path.dirname(importlib.util.find_spec("nominatim_api").origin), "sql", "sqlalchemy_functions.py")

OLD = '''    return "%s < 14.0 * exp(-0.2 * %s) - 0.03" % (compiler.process(dist, **kw),
                                                  compiler.process(rank, **kw))
'''
NEW = '''    r = compiler.process(rank, **kw)
    return ("%s < (CASE WHEN %s <= 4 THEN 5.0 WHEN %s <= 8 THEN 1.8 WHEN %s <= 12 THEN 0.6"
            " WHEN %s <= 17 THEN 0.16 WHEN %s <= 18 THEN 0.08 WHEN %s <= 19 THEN 0.04 ELSE 0.02 END)"
            % (compiler.process(dist, **kw), r, r, r, r, r, r))
'''
src = open(PATH).read()
if NEW in src:
    print("already patched")
else:
    assert src.count(OLD) == 1, "上流のコードが変わった。書き換える場所を確かめる"
    open(PATH, "w").write(src.replace(OLD, NEW))
    print("patched", PATH)
