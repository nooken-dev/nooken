"""A coastal relay operator with coral gills and a towable listening buoy."""

from math import cos, sin

from mesh import circle, line, loft, orb, part, reset, strand
from neighbors import eyes, field_book, pencil
from player import SIDES, arms, phone


def gills(side, key):
    # Each fan swings on one ear pivot. Sweep the filaments behind the cheeks
    # so the headset and the forward-looking face remain unobstructed.
    part("Ear" + key, (side * .348, 1.202, -.121), "Head")
    for x, y, angle, length in ((.308, 1.323, .93, .302),
                                (.386, 1.23, .19, .278),
                                (.345, 1.093, -.71, .255)):
        def point(t, offset=0, depth=0):
            u = t * length
            v = offset + .032 * t * (t - .7)
            return (side * (x + u*cos(angle) - v*sin(angle)),
                    y + u*sin(angle) + v*cos(angle), -.089 - .101*t + depth)

        strand([(*point(t), r, r*.87) for t, r in
                ((0, .067), (.42, .062), (.83, .049), (.98, .032), (1.03, .006))],
               "raspberry", 14, 3, fade=.18)
        for sign in (-1, 1):
            for t, h in ((.28, .096), (.49, .094), (.70, .082)):
                strand([(*point(t, sign*.026), .031),
                        (*point(t+.083, sign*h*.7), .033),
                        (*point(t+.17, sign*h), .022),
                        (*point(t+.223, sign*(h+.007)), .004)],
                       "raspberry", 10, 2, start=.91, tip=1.36)
        strand([(*point(t, 0, z), r) for t, z, r in
                ((.03, .04, .023), (.34, .049, .024), (.7, .045, .019), (.95, .032, .005))],
               "tongue", 10, 3)


def head():
    part("Head", (0, .859, .01), "Body")
    orb((0, 1.189, 0), (.447, .306, .351), "cloud", 44, 26, e=.87,
        shape=lambda p, a, u: (p.x * (1 - .21*p.y), p.y, p.z), light=.22)
    for s, k in SIDES:
        # Paired nostrils and freckles above each cheek, no projecting muzzle.
        orb((s*.047, 1.171, .350), (.009, .012, .006), "raspberry", 10, 6)
        orb((s*.267, 1.128, .294), (.063, .028, .014), "rose", 20, 10,
            rot=(.14, s*.50, 0))
        for x, y, z, r in ((.307, 1.198, .275, .013), (.335, 1.174, .254, .009),
                           (.344, 1.214, .242, .016)):
            orb((s*x, y, z), (r, r, .009), "tongue", 10, 6, rot=(0, s*.67, 0))
        gills(s, k)

    part("Smile", (0, 1.111, .345), "Head")
    strand([(i*.028, 1.105 + .032*(i/4)**4, .347 - .007*(i/4)**2,
             .009 if abs(i) < 4 else .005) for i in range(-4, 5)], "chocolate", 10, 2)
    part("Joy", (0, 1.109, .345), "Head")
    orb((0, 1.11, .337), (.095, .049, .021), "chocolate", 20, 12,
        shape=lambda p, a, u: (p.x*(1+5*p.y), p.y, p.z), rot=(.22, 0, 0))
    orb((0, 1.09, .352), (.052, .022, .01), "tongue", 16, 8, rot=(.22, 0, 0))
    eyes(.188, 1.206, .325, .29, .049, .059)


def paddle():
    part("Tail", (0, .41, -.128), "Body")
    # A continuous fin membrane surrounds the tapered, muscular centre.
    path = [(0, .405, -.125, .062, .087), (.021, .366, -.296, .049, .125),
            (.108, .343, -.454, .043, .153), (.249, .388, -.556, .04, .161),
            (.397, .478, -.576, .034, .127), (.480, .569, -.562, .022, .075),
            (.507, .621, -.551, .004, .011)]
    strand(path, "tongue", 18, 4, out=(0, 1, 0), fade=.12)
    strand([(*p[:3], w, w) for p, w in zip(path, (.093, .099, .083, .068, .047, .023, .002))],
           "cloud", 18, 4, out=(0, 1, 0), fade=.15)


def radio():
    # The orange gasket wraps the receiver. Recess the aerial beside the
    # collar, away from the arms and the scarf ends.
    orb((-.112, .589, .195), (.078, .107, .045), "navy", 16, 10, e=.39)
    orb((-.112, .592, .224), (.072, .097, .028), "gold", 16, 10, e=.38)
    orb((-.112, .639, .25), (.055, .031, .012), "navy", 16, 8, e=.4)
    for i in range(4):
        h = .006 + .004*i
        orb((-.145+.021*i, .615+h, .262), (.006, h, .003), "aqua", 8, 6, e=.45)
    for y in (.535, .556, .577):
        orb((-.112, y, .252), (.042, .005, .005), "deepsea", 10, 6, e=.6)
    line([(-.155, .675, .175), (-.173, .762, .152), (-.19, .84, .104)],
         .014, "navy", 10, 3, taper=1.)
    orb((-.19, .84, .104), (.019, .025, .018), "gold", 12, 8)
    orb((-.091, .691, .204), (.02, .021, .019), "raspberry", 12, 8, e=.55)


def hydrophone():
    # Reel, coiled cable and a docked capsule on the back of the vest.
    orb((.016, .61, -.196), (.182, .139, .056), "deepsea", 20, 12, e=.55)
    reel = (-.041, .61, -.253)
    orb(reel, (.113, .113, .026), "gold", 24, 14)
    for r in (.069, .093):
        circle((-.041, .61, -.275), (r, r), .013, "navy", 28)
    orb((-.041, .61, -.28), (.043, .043, .012), "butter", 16, 10)
    line([(-.041, .703, -.275), (.045, .722, -.26), (.118, .717, -.246),
          (.134, .663, -.246)], .013, "navy", 8, 3, taper=1.)
    orb((.134, .591, -.246), (.051, .089, .047), "gold", 16, 10, e=.62)
    orb((.134, .542, -.246), (.049, .051, .046), "navy", 16, 10)
    circle((.134, .574, -.246), (.052, .048), .01, "butter", 16, "xz")


def vest():
    part("Body", (0, .437, 0), "Root")
    orb((0, .456, 0), (.226, .204, .188), "deepsea", 20, 12, e=.86)
    loft([(.379, .218, .192), (.424, .252, .22), (.555, .248, .213),
          (.694, .229, .202), (.776, .18, .157), (.825, .122, .12)], "teal", 28, 2)
    loft([(.368, .221, .195), (.386, .245, .214), (.418, .255, .222)], "deepsea", 28)
    loft([(.416, .257, .223), (.439, .257, .224)], "mint", 28)
    orb((0, .835, 0), (.157, .117, .145), "cloud", 20, 10)
    orb((0, .795, 0), (.228, .088, .20), "duckegg", 24, 12, e=.78)
    line([(0, .421, .22), (0, .564, .214), (0, .708, .203), (0, .798, .194)],
         .017, "deepsea", 8, 3, taper=1.)
    orb((0, .694, .223), (.018, .032, .01), "butter", 10, 8, e=.55)
    orb((.115, .532, .185), (.084, .072, .031), "deepsea", 16, 10, e=.44, rot=(0, .4, 0))
    orb((.12, .58, .199), (.085, .027, .029), "mint", 16, 8, e=.55, rot=(0, .4, 0))
    orb((.133, .58, .226), (.013, .013, .009), "gold", 10, 6)
    radio()
    hydrophone()
    arms("deepsea", "mint", "cloud", "cloud", True)


def legs():
    for s, k in SIDES:
        x = s*.098
        part("Thigh" + k, (x, .437, 0), "Root")
        orb((x, .35, .003), (.093, .148, .11), "deepsea", 16, 10, e=.89)
        part("Calf" + k, (x, .26, .006), "Thigh" + k)
        orb((x, .203, 0), (.068, .136, .074), "cloud", 16, 10)
        part("Foot" + k, (x, .104, 0), "Calf" + k)
        loft([(0, .066, .088, x, .043), (.012, .082, .107, x, .045),
              (.061, .089, .11, x, .045), (.096, .084, .094, x, .032),
              (.12, .073, .076, x, .01), (.157, .066, .069, x)], "duckegg", 18, 2, ex=.84)
        loft([(.01, .082, .108, x, .045), (.035, .09, .112, x, .045)], "navy", 18, ex=.84)
        loft([(.135, .074, .078, x), (.165, .074, .078, x)], "deepsea", 18)


def make():
    reset()
    part("Root")
    vest()
    legs()
    paddle()
    head()
    pencil()
    phone()
    field_book()
