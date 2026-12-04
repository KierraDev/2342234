"""Build the Creator Mode costumes from Telegram's Teddy Bear TGS.

The source is gift 5170233102089322756, mirrored at
https://denzyve.github.io/cdn-telegram-gifts/assets/tgs/gift_5170233102089322756.tgs
"""
import argparse
import colorsys
import copy
import gzip
import json
import math
from pathlib import Path


def static(value):
    return {"a": 0, "k": value}


def color(hex_value):
    return [int(hex_value[offset:offset + 2], 16) / 255 for offset in (0, 2, 4)]


def transform():
    return dict(p=static([0, 0, 0]), a=static([0, 0, 0]), s=static([100, 100, 100]),
                r=static(0), o=static(100))


def group(shape, fill, border=None):
    items = [shape, {"ty": "fl", "c": static(color(fill)), "o": static(100), "r": 1}]
    if border:
        items.append({"ty": "st", "c": static(color(border)), "o": static(100),
                      "w": static(5), "lc": 2, "lj": 2})
    items.append({"ty": "tr", **transform()})
    return {"ty": "gr", "it": items}


def polygon(points, fill, border=None):
    handles = [[0, 0] for _ in points]
    return group({"ty": "sh", "ks": static({"i": handles, "o": handles, "v": points, "c": True})},
                 fill, border)


def oval(x, y, width, height, fill, border=None):
    return group({"ty": "el", "p": static([x, y]), "s": static([width, height]), "d": 1}, fill, border)


def rectangle(x, y, width, height, rounding, fill, border=None):
    return group({"ty": "rc", "p": static([x, y]), "s": static([width, height]),
                  "r": static(rounding), "d": 1}, fill, border)


def outline(shape, fill, width):
    return {"ty": "gr", "it": [
        shape, {"ty": "st", "c": static(color(fill)), "o": static(100),
                "w": static(width), "lc": 2, "lj": 2},
        {"ty": "tr", **transform()},
    ]}


def ring(x, y, width, height, fill, stroke):
    return outline({"ty": "el", "p": static([x, y]), "s": static([width, height]), "d": 1}, fill, stroke)


def line(points, fill, stroke):
    handles = [[0, 0] for _ in points]
    return outline({"ty": "sh", "ks": static({"i": handles, "o": handles, "v": points, "c": False})},
                   fill, stroke)


def snowflake():
    arms = []
    for spoke in range(6):
        angle = spoke * math.pi / 3

        def point(x, y):
            return [round(x * math.cos(angle) - y * math.sin(angle), 2),
                    round(x * math.sin(angle) + y * math.cos(angle), 2)]

        arms.append(line([point(0, 0), point(0, -166)], WHITE, 17))
        arms.append(line([point(-45, -112), point(0, -82), point(45, -112)], WHITE, 16))
    return arms


def stars(x, y, outer, inner, count=5):
    return [[round(x + math.sin(i * math.pi / count) * (inner if i % 2 else outer), 2),
             round(y - math.cos(i * math.pi / count) * (inner if i % 2 else outer), 2)]
            for i in range(count * 2)]


def layer(index, name, shapes, end, parent=None):
    result = {"ty": 4, "ind": index, "nm": name, "ddd": 0, "sr": 1,
              "ks": transform(), "shapes": list(reversed(shapes)), "ip": 0, "op": end, "st": 0, "bm": 0}
    if parent is not None:
        result["parent"] = parent
    return result


def recolor(animation, hue, saturation):
    def shade(rgb):
        old_hue, lightness, old_saturation = colorsys.rgb_to_hls(*rgb)
        if old_saturation < 0.1 or lightness < 0.09 or not 0.015 < old_hue < 0.2:
            return rgb
        new_hue = (hue + (old_hue - 0.095) * 0.35) % 1
        new_saturation = min(0.94, old_saturation * saturation)
        return [round(c, 4) for c in colorsys.hls_to_rgb(new_hue, lightness, new_saturation)]

    def update(prop, stops=None):
        def replace(values):
            if stops is None:
                values[:3] = shade(values[:3])
            else:
                for start in range(1, stops * 4, 4):
                    values[start:start + 3] = shade(values[start:start + 3])
        if prop["a"] == 0:
            replace(prop["k"])
        else:
            for frame in prop["k"]:
                for key in ("s", "e"):
                    if key in frame:
                        replace(frame[key])

    def visit(value):
        if isinstance(value, dict):
            if value.get("ty") in ("fl", "st") and "c" in value:
                update(value["c"])
            elif value.get("ty") in ("gf", "gs") and "g" in value:
                update(value["g"]["k"], value["g"]["p"])
            for child in value.values():
                visit(child)
        elif isinstance(value, list):
            for child in value:
                visit(child)
    visit(animation)


WHITE = "FFFFFF"
NAVY = "202A57"
GOLD = "FFC65B"
DARK = "2E1828"

OUTFITS = {
    "astronaut": (0.57, 0.85, [
        ring(16, -106, 244, 186, "156C88", 24),
        ring(16, -106, 244, 186, "C7F5FF", 14),
        line([[-76,-163],[-50,-178],[-18,-190]], "FFFFFF", 6),
    ], [
        rectangle(0, 75, 156, 142, 40, "E9F7FC", "497AAD"),
        rectangle(0, 68, 96, 65, 14, "5083AA", "23496F"),
        rectangle(0, 65, 77, 42, 8, "213957"),
        oval(-22, 65, 14, 14, "5CE1D8"), oval(0, 65, 14, 14, "F8D074"),
        oval(22, 65, 14, 14, "FA7B93"), rectangle(0, 130, 94, 10, 4, "6F9FC4"),
    ], [polygon(stars(0, 0, 172, 70), WHITE)]),
    "pirate": (0.89, 0.88, [
        polygon([[-102,-161],[-137,-191],[-91,-183],[-46,-212],[-26,-234],[62,-234],[80,-200],
                 [139,-189],[109,-156],[51,-150],[-46,-150]], NAVY, GOLD),
        polygon([[-93,-170],[-58,-180],[58,-180],[106,-169],[86,-151],[-75,-153]], "8D3148"),
        oval(14, -202, 25, 30, GOLD),
    ], [
        polygon([[-65,16],[-16,22],[0,39],[18,23],[63,16],[78,137],[53,158],[-56,154],[-78,132]], "541F44", DARK),
        polygon([[-41,22],[-13,69],[17,69],[46,22],[58,137],[-51,137]], "F1C898", "A56A52"),
        polygon([[-66,29],[-48,22],[67,114],[67,137],[-64,56]], "B32E51", DARK),
        rectangle(15, 103, 35, 29, 6, GOLD, DARK),
    ], [
        rectangle(0, 1, 21, 174, 4, WHITE), rectangle(0,-29,117,18,4,WHITE),
        ring(0,-104,42,42,WHITE,15),
        polygon([[-92,11],[-63,46],[-58,28],[-39,71],[0,82],[39,71],[58,28],[63,46],[92,11],
                 [77,73],[35,103],[0,116],[-35,103],[-77,73]],WHITE),
    ]),
    "royal": (0.12, 0.83, [
        polygon([[-78,-161],[-93,-224],[-39,-201],[8,-239],[51,-202],[111,-222],[91,-161]], GOLD, "8A4F47"),
        rectangle(10,-165,172,26,8,"DB9052","8A4F47"),
        polygon(stars(9,-194,22,10,4),"DA527B"), oval(-48,-171,13,12,"9D4388"), oval(67,-171,13,12,"9D4388"),
    ], [
        polygon([[-67,9],[-8,32],[63,9],[79,118],[55,151],[-56,151],[-82,120]], "9A2D55", GOLD),
        oval(0,32,104,38,"FBEDC9", "8A4F47"),
        polygon(stars(0,76,37,18,4), GOLD, "B57546"),
    ], [polygon([[-132,63],[-157,-88],[-72,-35],[0,-137],[72,-35],[157,-88],[132,63]],WHITE),
        rectangle(0,88,264,22,7,WHITE)]),
    "alpine": (0.42, 0.86, [
        oval(11,-184,151,87,"2B7172","123B48"), oval(54,-220,47,38,"EFEACF","B6C7AB"),
        rectangle(12,-164,171,37,15,"E4AA6C","A56258"),
        rectangle(12,-165,143,10,5,"FBDAA8"),
    ], [
        oval(1,26,162,50,"F7B75D","986241"),
        polygon([[27,29],[59,32],[63,123],[27,125]],"F7B75D","986241"),
        rectangle(45,99,31,13,3,"F8E3B2"), rectangle(45,117,31,8,2,"CF6A51"),
    ], snowflake()),
    "arcade": (0.73, 1.0, [
        oval(9,-182,161,80,"304574",NAVY),
        polygon([[-76,-163],[67,-174],[145,-155],[105,-140],[-62,-145]],"4AE1DB",NAVY),
        polygon(stars(13,-185,23,10,4),"FBEF6B"),
    ], [
        polygon([[-66,15],[-20,18],[0,39],[23,18],[62,15],[79,125],[48,149],[-45,149],[-79,125]],"26366D",NAVY),
        rectangle(-49,89,29,79,8,"50D9DC"), rectangle(50,89,29,79,8,"50D9DC"),
        rectangle(0,91,9,99,4,"FBF47C"),
        polygon([[-31,48],[-4,53],[-16,71],[5,68],[-25,99],[-21,76],[-37,77]],"FBF47C"),
    ], [polygon([[-33,-157],[90,-157],[26,-26],[122,-26],[-74,158],[-22,36],[-104,36]],WHITE)]),
    "berry": (0.95, 0.82, [
        oval(8,-187,170,75,"9F356C","64204B"), oval(59,-201,54,30,"D76D90"),
        rectangle(15,-162,146,26,10,"DB6E91","8A345F"),
        oval(-39,-177,25,25,"FFE3AE"),
    ], [
        polygon([[-55,20],[-13,38],[10,36],[60,19],[70,121],[31,151],[-29,151],[-75,122]],"75406F","452448"),
        polygon([[-62,30],[-12,47],[-59,77]],"FFA0B8","9B4B76"),
        polygon([[61,29],[10,48],[58,76]],"FFA0B8","9B4B76"),
        oval(0,50,37,28,"FFCEC9","9B4B76"),
        oval(0,100,16,16,"FFE0C2"), oval(0,126,16,16,"FFE0C2"),
    ], [oval(-63,-50,134,148,WHITE), oval(63,-50,134,148,WHITE),
        polygon([[-126,-20],[0,134],[126,-20],[0,-50]],WHITE)]),
}


def write_tgs(destination, animation):
    data = gzip.compress(json.dumps(animation, separators=(",", ":"), ensure_ascii=True).encode(), 9, mtime=0)
    if len(data) > 65536:
        raise ValueError(f"{destination.name} exceeds Telegram's TGS size limit ({len(data)} bytes)")
    destination.write_bytes(data)


def generate(source, destination):
    base = json.loads(gzip.decompress(source.read_bytes()))
    parents = {item["ind"]: item.get("nm") for item in base["layers"]}
    if (parents.get(9), parents.get(12), base["w"], base["h"]) != ("Head", "Body", 512, 512):
        raise ValueError("Unexpected Teddy Bear animation layers")
    destination.mkdir(parents=True, exist_ok=True)
    for name, (hue, saturation, head, body, symbol) in OUTFITS.items():
        animation = copy.deepcopy(base)
        recolor(animation, hue, saturation)
        # Cosmetics inherit the existing animated head and body transforms.
        layers = animation["layers"]
        layers.insert(next(i for i, item in enumerate(layers) if item["ind"] == 12),
                      layer(102, "Costume", body, base["op"], parent=12))
        layers.insert(next(i for i, item in enumerate(layers) if item["ind"] == 6),
                      layer(101, "Headwear", head, base["op"], parent=9))
        write_tgs(destination / f"creator_bear_{name}_model.tgs", animation)
        pattern = layer(1, "Pattern", symbol, 60)
        pattern["ks"]["p"] = static([256, 256, 0])
        write_tgs(destination / f"creator_bear_{name}_pattern.tgs", {
            "v": base["v"], "fr": 60, "ip": 0, "op": 60, "w": 512, "h": 512,
            "ddd": 0, "assets": [], "layers": [pattern],
        })


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    generate(args.source, args.destination)
