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


def path(points, closed=True):
    handles = [[0, 0] for _ in points]
    return {"ty": "sh", "ks": static({"i": handles, "o": handles, "v": points, "c": closed})}


def polygon(points, fill, border=None):
    return group(path(points), fill, border)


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
    return outline(path(points, closed=False), fill, stroke)


def gradient(shape, start, end, stops, *, radial=False, opacity=100):
    colors = [value for position, hex_value in stops for value in (position, *color(hex_value))]
    fill = {"ty": "gf", "t": 2 if radial else 1, "s": static(start), "e": static(end),
            "o": static(opacity), "r": 1, "g": {"p": len(stops), "k": static(colors)}}
    if radial:
        fill.update(h=static(0), a=static(0))
    return {"ty": "gr", "it": [shape, fill, {"ty": "tr", **transform()}]}


def brushed_face(points, material):
    shadow, mid, light = material
    xs, ys = zip(*points)
    return gradient(path(points), [min(xs), min(ys)], [max(xs), max(ys)],
                    [(0, light), (0.32, mid), (0.53, shadow), (0.65, mid), (1, shadow)])


def blend(first, second, amount):
    return "".join(f"{round(255 * (a + (b - a) * amount)):02X}"
                   for a, b in zip(color(first), color(second)))


def extrude(points, material, *, depth=(7, 9), bevel=0.075):
    """Project the back, side walls and bevel of a solid into the TGS plane."""
    shadow, mid, light = material
    center = [sum(coord) / len(points) for coord in zip(*points)]
    back = [[x + depth[0], y + depth[1]] for x, y in points]
    inset = [[round(x + (center[0] - x) * bevel, 2), round(y + (center[1] - y) * bevel, 2)]
             for x, y in points]
    shape = [polygon(back, shadow)]
    signed_area = sum(x * b - a * y for (x, y), (a, b) in zip(points, points[1:] + points[:1]))
    winding = 1 if signed_area > 0 else -1
    for index, (x, y) in enumerate(points):
        following = (index + 1) % len(points)
        a, b = points[following]
        dx, dy = a - x, b - y
        edge_length = math.hypot(dx, dy)
        # A directional key light from the upper left hits each edge differently.
        brightness = 0.5 + 0.5 * winding * (dx - dy) / (math.sqrt(2) * edge_length)
        if winding * (dy * depth[0] - dx * depth[1]) > 0:
            wall = [points[index], points[following], back[following], back[index]]
            shape.append(polygon(wall, blend(shadow, mid, brightness * 0.75)))
        rim = [points[index], points[following], inset[following], inset[index]]
        shape.append(polygon(rim, blend(shadow, light, brightness)))
    shape.append(brushed_face(inset, material))
    return shape


def bevel_panel(x, y, width, height, radius, material):
    shadow, mid, light = material
    profile = {"ty": "rc", "p": static([x, y]), "s": static([width, height]),
               "r": static(radius), "d": 1}
    fill = gradient(profile, [x - width / 3, y - height / 2], [x + width / 4, y + height / 2],
                    [(0, light), (0.28, mid), (0.8, mid), (1, shadow)])
    return [rectangle(x + 2, y + 4, width + 4, height + 4, radius, shadow), fill]


def dome(x, y, width, height, material):
    shadow, mid, light = material
    profile = {"ty": "el", "p": static([x, y]), "s": static([width, height]), "d": 1}
    return gradient(profile, [x - width * 0.19, y - height * 0.23], [x + width * 0.49, y + height * 0.52],
                    [(0, light), (0.36, mid), (0.76, shadow), (1, shadow)], radial=True)


def gem(x, y, size, material):
    shadow, mid, light = material
    points = [[x, y - size], [x + size * 0.82, y], [x, y + size], [x - size * 0.82, y]]
    return [
        *extrude(points, material, depth=(2, 4), bevel=0.14),
        polygon([points[0], points[3], [x, y - size * 0.12]], light),
        polygon([points[1], points[2], [x, y - size * 0.12]], shadow),
        polygon([points[0], points[1], [x, y - size * 0.12]], mid)
    ]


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


def glint(x, y, size, peak):
    reflection = polygon(stars(x, y, size, size * 0.19, 4), "FFFBEA")
    keyframes = []
    for frame, opacity in [(0, 0), (peak - 6, 0), (peak, 94), (peak + 11, 0), (179, 0)]:
        keyframes.append({"t": frame, "s": [opacity], "i": {"x": [0.7], "y": [1]},
                          "o": {"x": [0.3], "y": [0]}})
    reflection["it"][-1]["o"] = {"a": 1, "k": keyframes}
    return reflection


def layer(index, name, shapes, end, parent=None):
    result = {"ty": 4, "ind": index, "nm": name, "ddd": 0, "sr": 1,
              "ks": transform(), "shapes": list(reversed(shapes)), "ip": 0, "op": end, "st": 0, "bm": 0}
    if parent is not None:
        result["parent"] = parent
    return result


def frame_costume(layers, end):
    # Leave room for the tall accessories at the peak of the bear's jump.
    framing = layer(103, "Costume framing", [], end)
    framing["ty"] = 3
    del framing["shapes"]
    framing["ks"]["a"] = static([256, 256, 0])
    framing["ks"]["p"] = static([256, 256, 0])
    bounds = [(0, 94), (7, 94), (14, 86), (24, 86), (33, 91), (39, 88), (50, 94),
              (78, 94), (94, 84), (105, 79), (117, 81), (134, 93), (179, 94)]
    framing["ks"]["s"] = {"a": 1, "k": [
        {"t": frame, "s": [scale, scale, 100],
         "i": {"x": [0.65, 0.65, 0.65], "y": [1, 1, 1]},
         "o": {"x": [0.35, 0.35, 0.35], "y": [0, 0, 0]}}
        for frame, scale in bounds
    ]}
    for item in layers:
        if "parent" not in item:
            item["parent"] = framing["ind"]
    layers.insert(0, framing)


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
GOLD = ("693719", "DEA441", "FFF1AF")
CHROME = ("173750", "75ABCC", "F0FBFF")
RUBY = ("57172D", "E34468", "FFD1CE")
JADE = ("123C3A", "3B887C", "ABE7BB")
NAVY = ("121429", "2A345E", "6575A3")
VIOLET = ("211940", "5E479B", "BDB4FF")
PINK = ("501943", "B95284", "FFD7E1")


OUTFITS = {
    "astronaut": (0.57, 0.85, [
        ring(20, -99, 249, 191, "132F4A", 27),
        ring(16, -106, 244, 186, "42728D", 21),
        ring(16, -106, 244, 186, "C4F1F6", 12),
        ring(16, -106, 225, 168, "336389", 4),
        oval(-48, -166, 54, 7, "E8FFFF"),
        line([[-84,-153],[-71,-164],[-53,-175],[-30,-181]], WHITE, 4),
        *bevel_panel(-103, -92, 24, 50, 9, CHROME),
        *bevel_panel(133, -99, 22, 38, 8, CHROME),
        dome(-102, -91, 13, 15, ("105461", "51D0CD", "E3FFFF")),
        dome(133, -100, 11, 12, ("105461", "51D0CD", "E3FFFF")),
    ], [
        *bevel_panel(-2, 77, 146, 132, 32, CHROME),
        *bevel_panel(-2, 66, 104, 71, 16, ("233B59", "4F8DAC", "C4E9EF")),
        *bevel_panel(-2, 61, 83, 44, 8, ("101A34", "214E63", "659FAA")),
        dome(-24, 62, 15, 15, ("105461", "51D0CD", "E3FFFF")),
        dome(-2, 62, 15, 15, GOLD), dome(20, 62, 15, 15, RUBY),
        *bevel_panel(-2, 119, 89, 11, 4, ("41688B", "83BCD6", "FFFFFF")),
    ], [polygon(stars(0, 0, 172, 70), WHITE)]),
    "pirate": (0.89, 0.88, [
        *extrude([[-104,-156],[-135,-190],[-96,-180],[-48,-204],[-27,-227],[50,-233],[78,-203],
                  [135,-185],[105,-154],[54,-148],[-45,-149]], NAVY, depth=(8, 11)),
        brushed_face([[-99,-176],[-59,-181],[-27,-167],[56,-174],[104,-178],[85,-158],[-74,-159]], RUBY),
        line([[-116,-181],[-92,-169],[-62,-158],[-34,-155]], "E7A949", 3),
        line([[69,-159],[97,-165],[117,-180]], "F8DF99", 3),
        dome(12,-198,45,38,GOLD),
        dome(12,-199,34,29,("422438","663752","A76069")),
        polygon(stars(12,-199,13,6,4),"FFE0A6"),
    ], [
        brushed_face([[-65,16],[-16,22],[0,39],[18,23],[63,16],[78,137],[53,158],[-56,154],[-78,132]],
                     ("36132D", "6B2851", "C36E86")),
        brushed_face([[-41,22],[-13,69],[17,69],[46,22],[58,137],[-51,137]],
                     ("71423B","D7A685","FFF2CC")),
        *extrude([[-65,29],[-49,20],[68,113],[67,135],[-64,55]], RUBY, depth=(4, 6)),
        *bevel_panel(21, 100, 35, 29, 6, GOLD),
        *bevel_panel(21, 99, 22, 16, 3, ("623228", "A9505C", "E19A80")),
        dome(-38,45,9,10,GOLD), dome(54,116,8,9,GOLD),
    ], [
        rectangle(0, 1, 21, 174, 4, WHITE), rectangle(0,-29,117,18,4,WHITE),
        ring(0,-104,42,42,WHITE,15),
        polygon([[-92,11],[-63,46],[-58,28],[-39,71],[0,82],[39,71],[58,28],[63,46],[92,11],
                 [77,73],[35,103],[0,116],[-35,103],[-77,73]],WHITE),
    ]),
    "royal": (0.12, 0.83, [
        *extrude([[-75,-159],[-92,-219],[-47,-195],[5,-236],[45,-195],[103,-221],[87,-156]],
                 GOLD, depth=(11, 9)),
        *bevel_panel(9, -165, 165, 24, 8, GOLD),
        *gem(5,-198,18,RUBY), *gem(-47,-172,10,VIOLET), *gem(60,-172,10,JADE),
        dome(-90,-217,14,14,GOLD), dome(5,-236,14,14,GOLD), dome(102,-219,14,14,GOLD),
        line([[-65,-159],[-23,-157],[23,-157],[71,-160]], "FFE79F", 3),
    ], [
        brushed_face([[-67,9],[-8,32],[63,9],[79,118],[55,151],[-56,151],[-82,120]], RUBY),
        line([[-61,34],[-77,111],[-53,141]], "DC954C", 6),
        line([[58,35],[74,114],[49,141]], "B87739", 6),
        dome(0,30,111,41,("896C61","DCD0AD","FFF5D9")),
        line([[-32,34],[-13,48],[9,49],[32,33]], "AA6936", 5),
        dome(0,69,55,59,GOLD), *gem(0,68,17,RUBY),
    ], [polygon([[-132,63],[-157,-88],[-72,-35],[0,-137],[72,-35],[157,-88],[132,63]],WHITE),
        rectangle(0,88,264,22,7,WHITE)]),
    "alpine": (0.42, 0.86, [
        dome(6,-184,162,94,JADE),
        dome(44,-220,47,40,("838976","CBD4B6","FFF6DC")),
        dome(38,-228,17,12,("A3AA8A","E7E8C9","FFF7E5")),
        *bevel_panel(7,-164,171,34,13,GOLD),
        *[line([[offset,-171],[offset+2,-159]],"AA6945",2) for offset in range(-65,76,13)],
        line([[-61,-176],[-40,-183],[19,-185],[66,-178]],"BEE0BD",3),
    ], [
        brushed_face([[20,22],[56,25],[65,112],[55,128],[23,126]], GOLD),
        dome(0,26,163,53,GOLD),
        dome(37,34,40,44,("95592D","EA9C52","FFE0A1")),
        *bevel_panel(44,100,30,11,3,("9B503A","E48962","FFDA9D")),
        *[line([[offset,117],[offset+1,129]],"BC733B",4) for offset in range(28,61,7)],
        dome(-30,20,30,31,CHROME),
        polygon(stars(-30,19,10,4,6),WHITE),
    ], snowflake()),
    "arcade": (0.73, 1.0, [
        dome(8,-179,164,92,NAVY),
        *extrude([[-78,-164],[61,-178],[137,-159],[101,-140],[-57,-143]],
                 ("154052","49C6CF","C7FBEF"), depth=(5, 9)),
        *gem(8,-184,15,GOLD),
        line([[-62,-162],[1,-171],[57,-175],[103,-164]], "ADFFF5", 3),
        *bevel_panel(-55,-125,25,30,7,VIOLET),
        *bevel_panel(78,-125,25,27,7,VIOLET),
        line([[-60,-129],[-50,-132]],"65F9FF",3), line([[73,-129],[85,-131]],"65F9FF",3),
    ], [
        brushed_face([[-66,15],[-20,18],[0,39],[23,18],[62,15],[79,125],[48,149],[-45,149],[-79,125]], NAVY),
        *bevel_panel(-48,87,27,68,8,("186167","44B3C5","A1FFF4")),
        *bevel_panel(47,87,27,68,8,("186167","44B3C5","A1FFF4")),
        *bevel_panel(0,87,10,91,4,CHROME),
        *extrude([[-36,43],[-8,45],[-19,63],[4,58],[-24,93],[-20,71],[-39,72]],GOLD,depth=(3,4)),
    ], [polygon([[-33,-157],[90,-157],[26,-26],[122,-26],[-74,158],[-22,36],[-104,36]],WHITE)]),
    "berry": (0.95, 0.82, [
        dome(4,-186,184,80,PINK),
        dome(42,-203,68,37,("74415D","D77C9B","FFD4C8")),
        *bevel_panel(6,-166,151,24,10,PINK),
        line([[-62,-177],[-43,-188],[-19,-194]], "F9B8BE", 3),
        dome(-46,-165,38,32,GOLD), *gem(-46,-166,11,RUBY),
    ], [
        brushed_face([[-55,20],[-13,38],[10,36],[60,19],[70,121],[31,151],[-29,151],[-75,122]], PINK),
        *extrude([[-67,29],[-48,28],[-5,48],[-52,80],[-65,76]],PINK,depth=(1,5),bevel=0.1),
        *extrude([[65,29],[49,28],[6,47],[51,79],[64,75]],PINK,depth=(3,5),bevel=0.1),
        line([[-52,45],[-32,47],[-12,51]], "FFB2CC", 3),
        line([[52,46],[32,49],[12,52]], "FFD0DD", 3),
        dome(0,51,39,33,GOLD), *gem(0,50,12,RUBY),
        dome(0,97,17,18,GOLD), dome(0,123,14,15,GOLD),
    ], [oval(-63,-50,134,148,WHITE), oval(63,-50,134,148,WHITE),
        polygon([[-126,-20],[0,134],[126,-20],[0,-50]],WHITE)]),
}

REFLECTIONS = {
    "astronaut": ((-64, -175, 13, 51), (112, -134, 10, 126)),
    "pirate": ((8, -208, 12, 63), (103, -170, 10, 118)),
    "royal": ((-89, -221, 12, 40), (3, -211, 15, 112)),
    "alpine": ((42, -227, 10, 54), (-48, -170, 9, 123)),
    "arcade": ((10, -183, 15, 47), (91, -164, 12, 133)),
    "berry": ((-46, -173, 12, 60), (45, -207, 10, 130)),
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
        head = [*head, *(glint(*reflection) for reflection in REFLECTIONS[name])]
        layers.insert(next(i for i, item in enumerate(layers) if item["ind"] == 6),
                      layer(101, "Headwear", head, base["op"], parent=9))
        frame_costume(layers, base["op"])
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
