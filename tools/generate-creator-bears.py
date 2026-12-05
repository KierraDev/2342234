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


def curved_path(vertices):
    points, incoming, outgoing = zip(*vertices)
    return {"ty": "sh", "ks": static({"i": incoming, "o": outgoing, "v": points, "c": True})}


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
SANTA_RED = ("63192C", "C73649", "FA8A80")
FROST = ("8AB3BF", "E4EBE4", "FFF8E7")


def looping_keys(value, *, shape=False):
    return {"a": 1, "k": [
        {"t": frame, "s": [value(frame)] if shape else value(frame),
         "i": {"x": [0.67], "y": [0.67]}, "o": {"x": [0.33], "y": [0.33]}}
        for frame in range(0, 181, 5)
    ]}


def hat_wind(frame, delay=0):
    phase = (frame - delay) * 2 * math.pi / 180
    return (8 * math.sin(phase * 2) + 17 * math.sin(phase * 4 - 0.62),
            7 * math.sin(phase * 3 + 0.4) + 14 * math.sin(phase * 5 - 1.10))


def bend_hat(shape):
    original = shape["ks"]["k"]

    def bend(frame):
        wind_x, wind_y = hat_wind(frame)
        vertices = []
        for x, y in original["v"]:
            distance = max(0, min(1, (x + 30) / 149)) ** 1.65
            free_edge = max(0, min(1, (-y - 158) / 37))
            factor = distance * free_edge
            vertices.append([round(x + wind_x * factor, 2), round(y + wind_y * factor, 2)])
        return {**original, "v": vertices}

    shape["ks"] = looping_keys(bend, shape=True)
    return shape


def motion_group(shapes, pivot, *, translation=None, rotation=None):
    pose = transform()
    pose["a"] = static([*pivot, 0])
    pose["p"] = static([*pivot, 0])
    if translation:
        pose["p"] = looping_keys(lambda frame: [
            round(origin + offset, 2) for origin, offset in zip([*pivot, 0], [*translation(frame), 0])
        ])
    if rotation:
        pose["r"] = looping_keys(lambda frame: [round(rotation(frame), 2)])
    return {"ty": "gr", "it": [*reversed(shapes), {"ty": "tr", **pose}]}


def new_year_hat():
    # A bent velvet crown, with the tip tucked behind the pompom.
    velvet = curved_path([
        ((-91, -159), (4, 17), (4, -22)),
        ((-64, -210), (-14, 14), (18, -16)),
        ((-12, -232), (-21, 0), (26, -1)),
        ((52, -221), (-21, -8), (20, 7)),
        ((95, -205), (-12, -1), (12, 0)),
        ((119, -190), (0, -12), (-3, 10)),
        ((80, -183), (19, 3), (-11, -1)),
        ((68, -158), (8, -9), (-22, 6)),
    ])
    fold = curved_path([
        ((20, -217), (-14, 0), (15, 2)),
        ((74, -197), (-12, -5), (10, 4)),
        ((106, -192), (-12, 0), (-10, 6)),
        ((78, -183), (8, 1), (-18, -1)),
        ((38, -198), (12, 6), (-10, -5)),
    ])
    return [
        gradient(bend_hat(velvet), [-72, -223], [82, -145],
                 [(0, "FFA299"), (0.28, "DC4A53"), (0.6, "A72542"), (0.79, "D64D64"), (1, "591B36")]),
        gradient(bend_hat(fold), [42, -219], [76, -174],
                 [(0, "F26365"), (0.55, "BE3047"), (1, "761B38")], opacity=92),
        line([[-65,-196],[-51,-211],[-28,-221],[-9,-223]], "FFB2A2", 3),
        line([[-67,-189],[-56,-195],[-49,-199]], "FDD2A9", 2),
        *[polygon(stars(x,y,radius,radius*0.36,4),"FFD5B0")
          for x,y,radius in [(-42,-205,6),(-25,-213,4),(-10,-205,7),(4,-216,3)]],
        motion_group([
            dome(114,-189,49,44,FROST),
            dome(99,-190,23,21,FROST), dome(116,-202,22,17,FROST),
            dome(127,-182,18,19,FROST), dome(119,-177,21,17,FROST),
            glint(123,-198,11,122),
        ], (113,-190), translation=lambda frame: hat_wind(frame, delay=2),
           rotation=lambda frame: 23 * math.sin((frame - 3) * math.pi / 30)),
        *bevel_panel(-6,-157,180,39,16,FROST),
        oval(-56,-153,47,19,"F9F4DF"), oval(-19,-151,45,20,"F8EEDD"),
        oval(21,-151,46,19,"FCF7E8"), oval(55,-153,42,18,"F5EEDE"),
        dome(-67,-159,27,26,FROST), dome(70,-159,22,26,FROST),
        dome(54,-158,27,25,GOLD),
        polygon(stars(54,-159,9,3.8,5),"FFF0B7"),
    ]


def new_year_coat():
    coat = curved_path([
        ((-69, 21), (0, 16), (12, -10)),
        ((-32, 18), (-14, -4), (13, 16)),
        ((3, 35), (-11, -5), (14, -6)),
        ((50, 16), (-13, -2), (9, 0)),
        ((69, 19), (-6, -6), (9, 29)),
        ((77, 132), (10, -32), (-11, 12)),
        ((4, 153), (24, 0), (-26, 0)),
        ((-74, 133), (9, 8), (-9, -38)),
    ])
    return [
        gradient(coat, [-61, 22], [83, 163],
                 [(0, "FA7D70"), (0.35, "D83A4F"), (0.71, "A9233C"), (1, "5D192D")]),
        line([[-63,40],[-61,76],[-65,115]], "F77772", 5),
        *bevel_panel(4,79,22,123,9,FROST),
        dome(0,27,125,43,FROST),
        *bevel_panel(4,110,146,26,10,("2A1728","4B293A","895064")),
        *bevel_panel(5,107,48,38,7,GOLD),
        *bevel_panel(5,107,27,18,5,("482236","5C2C42","8A5361")),
        *gem(5,105,10,GOLD),
        dome(5,65,21,24,GOLD), dome(5,42,20,19,GOLD),
        *[line([[x,130],[x+2,137]],"F6937E",2) for x in range(-47,51,9)],
        polygon([[-37,39],[-50,29],[-56,35],[-50,26],[-43,28],[-39,20],[-36,33]],"2C8267"),
        polygon([[-37,39],[-26,27],[-23,34],[-31,36],[-28,43]],"69BC8B"),
        dome(-38,37,12,12,RUBY), dome(-29,39,10,10,RUBY),
        motion_group([
            line([[47,34],[49,45],[55,52]],"DDAB62",3),
            dome(56,60,24,24,GOLD),
            line([[51,63],[61,64]],"80513D",2),
            dome(56,69,8,7,GOLD),
        ], (47,34), rotation=lambda frame: 24 * math.sin((frame - 5) * math.pi / 30)),
    ]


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
    "new_year": (0.028, 0.87, new_year_hat(), new_year_coat(), [
        polygon([[0,-148],[51,-65],[28,-66],[86,19],[52,17],[118,103],[-118,103],
                 [-52,17],[-86,19],[-28,-66],[-51,-65]], WHITE),
        rectangle(0, 119, 43, 42, 4, WHITE),
        polygon(stars(-130,-76,25,9,4), WHITE),
        polygon(stars(129,-45,27,10,4), WHITE),
    ]),
}

REFLECTIONS = {
    "astronaut": ((-64, -175, 13, 51), (112, -134, 10, 126)),
    "pirate": ((8, -208, 12, 63), (103, -170, 10, 118)),
    "royal": ((-89, -221, 12, 40), (3, -211, 15, 112)),
    "alpine": ((42, -227, 10, 54), (-48, -170, 9, 123)),
    "arcade": ((10, -183, 15, 47), (91, -164, 12, 133)),
    "berry": ((-46, -173, 12, 60), (45, -207, 10, 130)),
    "new_year": ((56, -166, 12, 52),),
}


def write_tgs(destination, animation):
    data = gzip.compress(json.dumps(animation, separators=(",", ":"), ensure_ascii=True).encode(), 9, mtime=0)
    if len(data) > 65536:
        raise ValueError(f"{destination.name} exceeds Telegram's TGS size limit ({len(data)} bytes)")
    destination.write_bytes(data)


def bell_profile(x, y, scale=1):
    points = [
        ((-19,9), (3,1), (-3,-4)), ((-15,2), (-2,4), (5,-6)),
        ((-11,-9), (0,5), (1,-8)), ((0,-18), (-6,0), (6,0)),
        ((11,-9), (-1,-8), (0,5)), ((15,2), (-5,-6), (2,4)),
        ((19,9), (3,-4), (-3,1)), ((0,13), (11,0), (-11,0)),
    ]
    return curved_path([
        ((x + px * scale, y + py * scale), (ix * scale, iy * scale), (ox * scale, oy * scale))
        for (px, py), (ix, iy), (ox, oy) in points
    ])


def winter_bell_pattern():
    bell = layer(1, "Bell silhouette", [
        group(bell_profile(0, 0, 6), WHITE),
        oval(0, 92, 54, 59, WHITE),
        ring(0, -117, 41, 47, WHITE, 14),
        polygon(stars(104,-89,26,10,4), WHITE),
    ], 60)
    bell["ks"]["p"] = static([256, 256, 0])
    return {"v": "5.5.2", "fr": 60, "ip": 0, "op": 60, "w": 512, "h": 512,
            "ddd": 0, "assets": [], "layers": [bell]}


def grade_holiday_hat(shapes):
    """Match the original cap to cranberry velvet and ivory fur."""
    def grade(values, offset):
        r, g, b = values[offset:offset+3]
        if r > 0.4 and g < 0.30 and b < 0.19:
            lightness = min(1, (r - 0.40) / 0.60)
            rgb = color(blend("421926", "E34D64", lightness))
        elif min(r,g,b) > 0.48 and max(r,g,b) - min(r,g,b) < 0.13:
            rgb = [min(1,r*1.04+0.025), min(1,g*0.99+0.014), b*0.88+0.013]
        else:
            return
        values[offset:offset+3] = [round(channel,4) for channel in rgb]

    for shape in shapes:
        if shape.get("ty") == "gr":
            grade_holiday_hat(shape["it"])
        elif shape.get("ty") in ("fl", "st") and shape["c"]["a"] == 0:
            grade(shape["c"]["k"], 0)
        elif shape.get("ty") == "gf" and shape["g"]["k"]["a"] == 0:
            for offset in range(1, shape["g"]["p"] * 4, 4):
                grade(shape["g"]["k"]["k"], offset)


def evergreen_wreath():
    tilt = -math.pi / 10

    def neck_point(angle, radius=1):
        x, y = 81 * radius * math.cos(angle), 44 * radius * math.sin(angle)
        return (round(x * math.cos(tilt) - y * math.sin(tilt), 2),
                round(17 + x * math.sin(tilt) + y * math.cos(tilt), 2))

    def ornament(shapes, position, angle, scale=100):
        item = motion_group(shapes, (0,0))
        item["it"][-1]["p"] = static([*position,0])
        item["it"][-1]["r"] = static(angle)
        item["it"][-1]["s"] = static([scale,scale,100])
        return item

    # Rounded branches use the same broad shading and heavy edge as the bear.
    sprig = curved_path([
        ((-4,0), (0,8), (0,-8)), ((11,-10), (-5,1), (2,-6)),
        ((28,-19), (-7,-2), (7,2)), ((31,-9), (4,-4), (7,-3)),
        ((50,-6), (-3,-6), (5,8)), ((39,9), (9,-2), (-4,0)),
        ((34,18), (6,-3), (-8,4)), ((13,13), (6,3), (-9,-1)),
    ])
    greens = [
        ("1A4D41", "297D63", "56AE7F", "9BE1A1"),
        ("205743", "358457", "6BB66C", "A8DC82"),
        ("1A504C", "2A8077", "4BAC91", "8BD4AE"),
    ]
    spine = [neck_point(2 * math.pi * index / 32) for index in range(32)]
    shapes = [
        outline(path([[x+2,y+5] for x,y in spine]), "514229", 35),
        outline(path(spine), "19483D", 36),
        outline(path([neck_point(2 * math.pi * index / 32, 0.94) for index in range(32)]),
                "38885F", 24),
    ]
    for radius, turn, scale in [(0.88, 125, 78), (1.03, 49, 100)]:
        for index in range(13):
            angle = 2 * math.pi * (index + radius) / 13
            root = neck_point(angle, radius)
            outer = neck_point(angle, radius + 0.1)
            direction = math.degrees(math.atan2(outer[1] - root[1], outer[0] - root[0]))
            edge, shade, mid, light = greens[index % len(greens)]
            shapes.append(ornament([
                outline(sprig, edge, 4.5),
                gradient(sprig, [20,-16], [27,18], [(0, light), (0.32, mid), (0.79, shade), (1, edge)]),
                line([[6,2],[20,1],[32,-2],[43,-3]], shade, 2.4),
                line([[15,-8],[20,-12],[25,-12]], light, 2.8),
            ], root, direction + turn + (index % 3 - 1) * 11, scale + index % 4 * 3))

    cone = curved_path([
        ((0,-17), (-7,0), (7,0)), ((13,-1), (-1,-8), (1,7)),
        ((-1,18), (9,0), (-8,0)), ((-13,1), (0,8), (0,-8)),
    ])
    scale_face = curved_path([
        ((-11,-2), (0,4), (1,-4)), ((0,-4), (-6,-4), (6,-4)),
        ((11,-2), (-1,-4), (0,4)), ((0,6), (6,-1), (-6,-1)),
    ])
    scales = [
        outline(cone, "543021", 3.8),
        gradient(cone, [-10,-14], [11,16], [(0,"D1975E"), (0.45,"A96941"), (1,"663A2B")]),
    ]
    for offset, size in [(8,73), (1,100), (-7,82)]:
        scales.append(ornament([
            outline(scale_face, "783F2B", 2.5),
            gradient(scale_face, [-4,-6], [3,6], [(0,"FFD78B"), (0.55,"D28A50"), (1,"A35534")]),
            line([[-7,-2],[-3,0]], "FFE2AB", 2),
        ], (0,offset), 0, size))

    for angle, turn in [(0.17,-40),(0.96,19),(1.87,-18),(2.62,-41),(3.3,25),(5.15,32)]:
        shapes.append(ornament(scales, neck_point(angle, 1.17), turn, 110))
    for angle in (0.53,1.34,2.25,2.92,3.8,4.52,5.63):
        x, y = neck_point(angle, 1.2)
        shapes.extend([
            oval(x+3,y+1,19,13,"713243"),
            dome(x+5,y+1,12,12,("87253D","D8475A","FFADB2")),
            dome(x-4,y-4,15,15,("93233C","E6445C","FF9C9C")),
            oval(x-6,y-7,4.5,2.8,"FFE1CF"),
        ])
    return shapes


def polish_imported_new_year(source):
    animation = json.loads(gzip.decompress(source.read_bytes()))
    layers = animation["layers"]
    parents = {item["ind"]: item.get("parent") for item in layers}
    if (parents.get(1), parents.get(6), parents.get(17), parents.get(20),
        animation["w"], animation["h"], animation["fr"]) != (3, 17, 20, 7, 512, 512, 60):
        raise ValueError("Unexpected layers in the supplied New Year animation")

    for item in layers:
        if item["ind"] in (1, 2, 3, 4, 5, 6):
            grade_holiday_hat(item["shapes"])

    bell = motion_group([
        ring(4,47,10,15,"E0A64E",2.5),
        dome(4,81,12,12,GOLD),
        gradient(bell_profile(4,65,1.30), [-14,44], [29,83],
                 [(0, "FFF4BD"), (0.25, "E8AE4D"), (0.56, "925426"), (0.76, "F8C660"), (1, "A6692C")]),
        line([[-14,75],[-4,79],[10,79],[24,75]], "FFE09D", 3.2),
        line([[-9,66],[-7,57],[-2,50]], "FFF1BE", 2),
        polygon(stars(8,64,7,2.4,4), "FFE09A"),
        glint(-5,57,13,112),
    ], (4,43), rotation=lambda frame: 20 * math.sin((frame - 2) * math.pi / 30))
    bell["it"][-1]["p"] = static([14,71,0])
    bell["it"][-1]["s"] = static([64,64,100])
    wreath_shapes = [*evergreen_wreath(), bell]

    decorations = [
        line([[143,95],[155,79],[174,70]],"F08088",2.3),
        polygon(stars(176,69,6.2,2.2,4),"FFE0A8"),
        polygon(stars(191,67,3.8,1.5,4),"F3C995"),
        glint(175,68,9,47),
    ]
    layers.insert(next(i for i, item in enumerate(layers) if item["ind"] == 2),
                  layer(104, "Velvet seam", decorations, animation["op"], parent=6))
    layers.insert(next(i for i, item in enumerate(layers) if item["ind"] == 20),
                  layer(105, "Tilted pine wreath and bell", wreath_shapes, animation["op"], parent=20))
    framing = layer(106, "Framing", [], animation["op"])
    framing["ty"] = 3
    del framing["shapes"]
    framing["ks"]["a"] = static([256, 256, 0])
    framing["ks"]["p"] = static([256, 256, 0])
    framing["ks"]["s"] = static([93, 93, 100])
    for item in layers:
        if "parent" not in item:
            item["parent"] = 106
    layers.insert(0, framing)
    return animation


def extra_bear_pattern():
    palm = layer(1, "Palm silhouette", [
        polygon([[-34,145],[-10,32],[-20,-18],[6,-20],[16,38],[1,147]], WHITE),
        polygon([[3,-17],[-119,-41],[-143,-70],[-99,-97],[-42,-90],[-5,-51],
                 [-28,-109],[11,-155],[45,-123],[55,-85],[22,-37],[71,-78],
                 [120,-73],[150,-37],[114,-38],[74,-25],[18,-12]], WHITE),
        polygon(stars(103,-117,21,8,4), WHITE),
    ], 60)
    palm["ks"]["p"] = static([256, 256, 0])
    return {"v": "5.5.2", "fr": 60, "ip": 0, "op": 60, "w": 512, "h": 512,
            "ddd": 0, "assets": [], "layers": [palm]}


def generate(source, destination, new_year_source=None, extra_source=None):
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
    if new_year_source:
        write_tgs(destination / "creator_bear_new_year_model.tgs", polish_imported_new_year(new_year_source))
        write_tgs(destination / "creator_bear_new_year_pattern.tgs", winter_bell_pattern())
    if extra_source:
        data = extra_source.read_bytes()
        animation = json.loads(gzip.decompress(data))
        if len(data) > 65536 or (animation["w"], animation["h"], animation["fr"]) != (512, 512, 60):
            raise ValueError("123.tgs does not meet the bundled sticker requirements")
        (destination / "123.tgs").write_bytes(data)
        write_tgs(destination / "creator_bear_123_pattern.tgs", extra_bear_pattern())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--new-year-source", type=Path)
    parser.add_argument("--extra-source", type=Path)
    args = parser.parse_args()
    generate(args.source, args.destination, args.new_year_source, args.extra_source)
