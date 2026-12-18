"""Island coding companions. All positions are in the field-kit rig's rest space."""

from math import cos, pi, sin, sqrt

from mesh import curve, line, loft, orb, part, reset, strand
from neighbors import eyes, field_book, pencil
from player import SIDES, arms, phone


def uniform(mark, fur, paw):
    """The symbols are stitched into the curved front and back of the shirt."""
    part("Body", (0, .437, 0), "Root")
    orb((0, .454, 0), (.225, .212, .189), fur, 20, 12, e=.89)
    loft([(.371, .221, .19), (.398, .248, .214), (.53, .251, .218),
          (.69, .234, .20), (.778, .18, .158), (.829, .11, .12)], "teal", 28, 2)
    loft([(.375, .224, .196), (.384, .244, .212), (.42, .254, .218)], "deepsea", 28)
    loft([(.41, .253, .219), (.427, .253, .219)], "mint", 28)
    orb((0, .8, 0), (.22, .082, .202), "duckegg", 24, 10, e=.78)
    orb((0, .842, 0), (.147, .083, .15), fur, 20, 10)

    for side in (1, -1):
        for path in mark:
            # Sample the same curvature on both sides so it also reads when
            # the worker is looking away at a desk or a shared screen.
            points = []
            for (x1, y1), (x2, y2) in zip(path, path[1:]):
                for i in range(1 if points else 0, 5):
                    x = x1 + (x2 - x1) * i / 4
                    y = y1 + (y2 - y1) * i / 4
                    z = (.218 - .115 * max(0, y - .53)) * sqrt(1 - (x / .24) ** 2)
                    points.append((x * side, y, (z + .005) * side))
            line(points, .016, "sugar", 8, 1, taper=1.)
    arms("teal", "mint", fur, paw, True)
    for s, k in SIDES:
        x = s * .098
        part("Thigh" + k, (x, .437, 0), "Root")
        orb((x, .35, .003), (.093, .148, .11), fur, 16, 10, e=.89)
        part("Calf" + k, (x, .26, .006), "Thigh" + k)
        orb((x, .203, 0), (.068, .136, .074), fur, 16, 10)
        part("Foot" + k, (x, .104, 0), "Calf" + k)
        loft([(0, .066, .088, x, .043), (.012, .082, .107, x, .045),
              (.061, .089, .11, x, .045), (.096, .084, .094, x, .032),
              (.12, .073, .076, x, .01), (.157, .063, .065, x)], paw, 18, 2, ex=.84)


def face(fur, width, height):
    part("Head", (0, .859, .01), "Body")
    orb((0, 1.196, 0), (width, height, .36), fur, 40, 24, e=.91,
        shape=lambda p, a, t: (p.x * (1 - p.y * .21), p.y, p.z), light=.235)


def expression(nose, width, tip, blush):
    """Movable mouth, lash, brow and eye pivots used by actor.gd."""
    orb((0, 1.079, .295), (width, .135, tip - .295), "sugar", 28, 16, e=.9)
    orb((0, 1.13, tip), (.044, .031, .027), nose, 16, 10,
        shape=lambda p, a, t: (p.x * (1 + p.y * 11), p.y, p.z))
    orb((-.01, 1.141, tip+.024), (.012, .005, .004), "vanilla", 10, 6)
    for s, k in SIDES:
        orb((s*.252, 1.115, .302), (.051, .023, .011), blush, 16, 8, rot=(.14, s*.62, 0))
    part("Smile", (0, 1.064, tip), "Head")
    for s, k in SIDES:
        strand([(0, 1.08, tip+.005, .006), (s*.027, 1.054, tip+.005, .008),
                (s*.053, 1.052, tip, .008), (s*.075, 1.067, tip-.004, .004)], "chocolate", 8, 2)
    part("Joy", (0, 1.057, tip), "Head")
    orb((0, 1.053, tip-.004), (.071, .047, .021), "chocolate", 18, 10, rot=(.18, 0, 0))
    orb((0, 1.034, tip+.009), (.043, .023, .011), "tongue", 14, 8, rot=(.18, 0, 0))


def fox():
    uniform([[(-.098, .658), (-.031, .594), (-.098, .53)], [(-.008, .527), (.096, .527)]],
            "sugar", "cloud")
    part("Tail", (0, .41, -.128), "Body")
    tuft = curve([(0,.431,-.124,.074), (.043,.386,-.25,.109), (.122,.387,-.379,.146),
                  (.211,.451,-.485,.137), (.261,.52,-.533,.103), (.295,.607,-.535,.059),
                  (.33,.69,-.5,.006)], 3)
    strand(tuft, ["cloud" if i < 10 else "sugar" for i in range(len(tuft))], 20, 1, fade=.14)
    face("sugar", .407, .346)
    for s, k in SIDES:
        # A sweep of powder-blue guard hairs breaks the cheek silhouette.
        for j in range(2):
            strand([(s*.24,1.137-j*.064,.035,.114,.13),
                    (s*.362,1.102-j*.064,.028,.082,.107),
                    (s*(.451-j*.034),1.118-j*.072,.02,.039,.064),
                    (s*(.503-j*.038),1.161-j*.077,.014,.002,.003)],
                   "cloud" if j else "sugar", 14, 2)
        part("Ear" + k, (s*.255, 1.386, -.04), "Head")
        loft([(1.305,.154,.097,s*.23,-.047), (1.42,.153,.108,s*.255,-.049),
              (1.541,.109,.089,s*.308,-.06), (1.666,.053,.054,s*.363,-.067),
              (1.734,.008,.016,s*.386,-.071)], "sugar", 22, 2)
        loft([(1.416,.072,.024,s*.276,.038), (1.46,.112,.038,s*.279,.028),
              (1.56,.075,.036,s*.322,.007), (1.65,.03,.02,s*.359,-.016),
              (1.69,.004,.004,s*.373,-.026)], "cloud", 18, 2)
        part("Head")
        strand([(s*.058,1.541,.008,.036,.044), (s*.002,1.56,.078,.042,.039),
                (-s*.038,1.591,.1,.028,.028), (-s*.066,1.626,.124,.002,.002)],
               "sugar", 12, 2)
    expression("navy", .185, .427, "sorbet")
    eyes(.162, 1.22, .34, .36, .047, .062, True)


def red_panda():
    uniform([[(-.071,.663), (.071,.663), (.071,.516), (-.071,.516), (-.071,.677)]],
            "bark", "deepsea")
    part("Tail", (0, .41, -.128), "Body")
    # Two closely spaced rings at each colour break keep the normals smooth
    # all the way around the curl and avoid coplanar seams between stripes.
    def ring(t):
        a = t * 2.17
        return (-.326*(1-cos(a)), .405-.13*sin(a)+.24*t*t, -.139-.507*sin(a), .094+.035*sin(t*pi))

    tail = [ring((i + u) / 6) for i in range(6) for u in (.01, .32, .66, .99)]
    for a in (.4, .8, 1.2, 1.55):
        x, y, z, r = ring(1)
        t = r * sin(a)
        tail.append((x - .44*t, y + .78*t, z + .45*t, r*cos(a)))
    strand(tail, ["tangelo" if i // 4 in (0, 2, 4) else "cocoa" for i in range(len(tail))],
           20, 1, fade=.12)
    face("tangelo", .42, .337)
    for s, k in SIDES:
        part("Ear" + k, (s*.303, 1.396, -.05), "Head")
        rot = (.05, s*.27, -s*.52)
        orb((s*.321,1.45,-.043), (.145,.166,.087), "vanilla", 22, 14, rot=rot)
        orb((s*.327,1.454,.001), (.111,.128,.078), "bark", 20, 12, rot=rot)
        orb((s*.338,1.449,.044), (.08,.088,.044), "cocoa", 18, 10, rot=rot)
        part("Head")
        orb((s*.199,1.144,.249), (.177,.136,.092), "cocoa", 22, 14, rot=(.08, s*.405, -s*.56))
        strand([(s*.081,1.187,.365,.013,.013), (s*.115,1.127,.36,.04,.028),
                (s*.202,1.048,.317,.055,.035), (s*.295,1.042,.25,.052,.038),
                (s*.388,1.091,.176,.042,.032), (s*.469,1.134,.091,.003,.004)],
               "vanilla", 14, 3, fade=.12)
        orb((s*.193,1.335,.272), (.095,.056,.036), "vanilla", 20, 10, rot=(-.39,s*.4,-s*.18))
    expression("ink", .169, .413, "sorbet")
    eyes(.175, 1.209, .35, .361, .046, .056)


def rabbit():
    uniform([[(-.117,.652), (-.009,.652)], [(-.063,.651), (-.063,.517)],
             [(.019,.65), (.084,.65), (.109,.628), (.099,.602), (.05,.584),
              (.095,.582), (.114,.55), (.093,.518), (.019,.518)]], "lilac", "sugar")
    part("Tail", (0, .41, -.128), "Body")
    orb((0,.424,-.237), (.122,.128,.127), "sugar", 20, 12, e=.91)
    face("lilac", .389, .335)
    for s, k in SIDES:
        part("Ear" + k, (s*.157, 1.412, -.052), "Head")
        if s < 0:
            # The long ear doubles back over the left temple.
            strand([(-.14,1.39,-.055,.084,.07), (-.207,1.567,-.055,.111,.078),
                    (-.293,1.67,-.018,.111,.079), (-.392,1.626,.044,.101,.071),
                    (-.45,1.512,.113,.088,.064), (-.449,1.45,.124,.014,.012)],
                   "lilac", 20, 4, out=(.18,.11,1))
            orb((-.414,1.562,.132), (.053,.09,.039), "rose", 18, 10, rot=(-.52,0,-.38))
        else:
            rot = (.075,.18,-.208)
            orb((.199,1.644,-.037), (.109,.309,.08), "lilac", 24, 16, e=.849, rot=rot)
            orb((.204,1.676,.012), (.071,.239,.044), "rose", 20, 14, e=.867, rot=rot)
        part("Head")
        orb((s*.194,1.087,.194), (.166,.119,.12), "sugar", 20, 12, rot=(.17,s*.51,.02))
    expression("raspberry", .193, .393, "rose")
    eyes(.151, 1.216, .341, .37, .045, .063)


CAST = {"fox": fox, "red_panda": red_panda, "rabbit": rabbit}


def make(species):
    reset()
    part("Root")
    CAST[species]()
    pencil()
    phone()
    field_book()
