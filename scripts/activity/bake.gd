extends SceneTree
## The mail run. Offline vector drawings rendered by Godot itself. The game
## only loads the finished 16:10 SpriteFrames belonging to a desk's paint.

const SIZE := Vector2i(192,120)
const FOLDER := "res://features/activity/"
const NAMES := ["harbour", "apricot", "ink", "wisteria", "tide", "sunflower"]
# Lacquer, bright edge, brim, scarf, fold, sky, horizon, amber and dusk.
const PALETTE := [
    "0c8881 4dc5a9 155361 fa6641 be433f 1896bc 83dce1 ffc55a 525795",
    "db5663 ff9f84 8d3c56 20b69c 13848b 40a3c0 b5e9dc ffd16d 745993",
    "41467a 717bb7 292f57 ffb03c e46c39 396fa9 79ccd5 ffa76b 393d7d",
    "975cc1 ce9bef 603c81 fa894d cc5362 5795d7 b5dfea ffbc84 7655ac",
    "297bb7 52c4e4 264a82 ff634c c33549 1e92be 8fe5d9 ffc261 345399",
    "e89628 ffd56d 975335 199384 106469 3194ae 9fe1d7 ffbc62 555a94",
]

const PAPER := """
<svg xmlns="http://www.w3.org/2000/svg" width="320" height="200" viewBox="0 0 320 200">
<defs>
  <linearGradient id="sky" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#{sky}"/><stop offset="1" stop-color="#{horizon}"/>
  </linearGradient>
  <linearGradient id="dusk" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#25254f"/><stop offset=".67" stop-color="#{dusk}"/>
    <stop offset="1" stop-color="#f78a77"/>
  </linearGradient>
  <linearGradient id="morning" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#ffe38b"/><stop offset="1" stop-color="#ff834f"/>
  </linearGradient>
  <linearGradient id="cheek" x1="0" x2=".25" y1="0" y2="1">
    <stop offset="0" stop-color="#fffef1"/><stop offset=".72" stop-color="#fff8e3"/>
    <stop offset="1" stop-color="#ffd4a4"/>
  </linearGradient>
  <linearGradient id="crown" x1=".3" x2=".7" y1="0" y2="1">
    <stop offset="0" stop-color="#{edge}"/><stop offset=".76" stop-color="#{coat}"/>
    <stop offset="1" stop-color="#{trim}"/>
  </linearGradient>
</defs>
<g stroke-linejoin="round" stroke-linecap="round">
"""

const CLOUD := """
<path d="M-45 0Q-51 -14 -34 -15Q-26 -28 -14 -22C-8 -49 24 -44 25 -19Q43 -24 44 -10Q57 -12 58 0Z"/>
"""

const STAR := """
<path d="M0 -13C2 -4 4 -2 11 0C4 2 2 4 0 13C-2 4 -4 2 -11 0C-4 -2 -2 -4 0 -13Z"/>
"""

const SCARF := """
<path d="M125 82Q136 105 169 112Q198 117 213 111L218 126Q201 139 169 137Q127 132 113 100Q112 86 125 82Z"
  fill="#{scarf}" stroke="#172f49" stroke-width="5"/>
<path d="M132 110Q161 130 200 124Q173 142 132 110" fill="#{fold}"/>
"""

# A small peaked cap with a brass gull pin and an under-brim in shadow.
const HAT := """
<path d="M-49 -2C-73 -22 -40 -40 -6 -40C24 -41 55 -30 51 -7L41 4L-42 7Z"
  fill="url(#crown)" stroke="#172f49" stroke-width="5.7"/>
<path d="M-46 -18Q-42 -25 -24 -29" fill="none" stroke="#fffad9" opacity=".52" stroke-width="5"/>
<path d="M-49 -4Q-10 -14 46 -6L42 9Q-2 4 -47 14Z" fill="#{trim}" stroke="#172f49" stroke-width="5"/>
<path d="M-39 3Q-3 -4 31 0" stroke="#ffca57" stroke-width="4" fill="none"/>
<path d="M-1 4Q18 1 44 3Q72 7 65 15Q48 23 10 17Z" fill="#172f49"/>
<path d="M16 7Q42 5 58 10" fill="none" stroke="#40546c" stroke-width="4"/>
<circle cx="7" cy="-12" r="15" fill="#ffd05b" stroke="#172f49" stroke-width="4"/>
<path d="M-2 -14Q4 -15 7 -9Q11 -15 17 -14" fill="none" stroke="#754337" stroke-width="4"/>
"""

const EYE := """
<ellipse rx="10.4" ry="12.2" fill="#172f49"/>
<circle cx="3.2" cy="-4.2" r="3.7" fill="#fffef4"/>
"""

const BILL := """
<path d="M232 79Q247 76 260 82Q274 87 276 97Q272 107 250 109Q239 110 229 104Q221 87 232 79Z"
  fill="#f28130" stroke="#172f49" stroke-width="5"/>
<path d="M231 84Q249 81 261 90Q267 93 269 97Q249 101 230 96Z" fill="#ffca49"/>
<path d="M225 95Q237 102 259 99" fill="none" stroke="#a65632" stroke-width="3.8"/>
<path d="M240 86L248 87" stroke="#ffe991" stroke-width="4"/>
"""

const LETTER := """
<rect x="-61" y="-33" width="122" height="66" rx="8" fill="#ffddaa" stroke="#172f49" stroke-width="5.5"/>
<path d="M-57 27L-15 -2L16 -2L57 27" stroke="#dc8f6a" stroke-width="4" fill="#fff8dc"/>
<path d="M-55 -28H55L55 -24L8 7Q0 13 -8 7L-55 -24Z" fill="#ffffec"/>
<path d="M-57 -23L-8 8Q0 14 8 8L57 -23" stroke="#a26a54" stroke-width="4.2" fill="none"/>
<circle cy="6" r="14" fill="#ea4f40" stroke="#ae3f36" stroke-width="3"/>
<path d="M0 -2Q2 4 8 6Q2 8 0 14Q-2 8 -8 6Q-2 4 0 -2Z" fill="#fff0a6"/>
"""

const WING := """
<path d="M125 101Q140 124 112 138Q88 148 69 133Q47 140 45 117Q25 112 34 90Q24 77 28 56Q31 38 45 43
 Q63 65 86 71C106 77 119 86 125 101Z" fill="#b8dae2" stroke="#172f49" stroke-width="5.7"/>
<path d="M117 94Q126 110 104 118Q60 116 39 80Q31 68 35 54Q36 46 43 49Q63 71 86 77Q107 82 117 94Z"
 fill="#fffbe8"/>
<path d="M33 81Q54 78 61 67Q49 59 43 49Q37 45 34 51Q28 64 33 81Z" fill="#244462"/>
<path d="M35 93Q45 99 57 100Q54 109 48 113Q37 109 35 93Z" fill="#244462"/>
<path d="M35 86Q45 97 63 102M46 113Q55 119 71 119M69 133Q78 134 90 131"
  stroke="#172f49" stroke-width="4.4" fill="none"/>
<path d="M80 86Q101 95 103 99" stroke="#a5c9d9" stroke-width="5" fill="none"/>
"""


static func group(transform: String, inner: String) -> String:
    return '<g transform="%s">%s</g>' % [transform,inner]


static func sparkle(x: int, y: int, size: float, color := "fffacc") -> String:
    return group("translate(%d %d) scale(%.3f)" % [x,y,size], '<g fill="#%s">%s</g>' % [color,STAR])


static func busy(frame: int) -> String:
    var phase := frame * TAU / 8.
    var lift := cos(phase)
    var tilt := sin(phase)
    var pan := frame * 20
    var img := """
    <rect width="320" height="200" fill="url(#sky)"/>
    <circle cx="269" cy="45" r="36" fill="#fffbc1" opacity=".21"/>
    <circle cx="269" cy="45" r="28" fill="#{amber}"/>
    <path d="M0 145Q46 102 94 149L183 154Q219 112 241 132Q291 108 320 121V200H0Z" fill="#428c9f"/>
    <path d="M0 148Q31 127 58 137Q91 132 126 156L249 155Q286 136 320 139V200H0Z" fill="#246880"/>
    <path d="M0 151H320V200H0Z" fill="#34b4be"/>
    <path d="M0 175Q48 157 96 174Q134 187 220 173Q264 162 320 171V200H0Z" fill="#1687a3"/>
    <path d="M263 158h42M251 165h25M278 179h22M244 188h29" stroke="#ffe6a7" stroke-width="5"/>
    <g fill="#fff6df" opacity=".79">
    """
    for i in [-160,0,160,320]:
        img += group("translate(%d 50) scale(.56)" % (i + 63 - pan), CLOUD)
        img += group("translate(%d 104) scale(.91)" % (i + 155 - pan), CLOUD)
    img += "</g>"
    img += sparkle(290,113,.8+.26*lift)
    img += sparkle(119,31,.68+.19*tilt)
    img += """
    <g stroke="#e3faf1" stroke-width="5">
      <path d="M8 91H83M24 110H61M21 127H96" opacity=".76"/>
    </g>
    """
    var bird := """
    <path d="M151 105Q154 74 133 57Q112 43 105 45Q99 48 106 65Q86 57 87 69Q89 82 99 92L131 119Z"
       fill="#9ec9d9" stroke="#172f49" stroke-width="5"/>
    <path d="M116 118Q98 143 74 145Q62 147 71 156L87 161Q72 173 91 175Q113 173 136 150Z"
       fill="#f88435" stroke="#172f49" stroke-width="5"/>
    <path d="M109 92Q125 86 135 65Q150 26 188 29Q237 24 243 76L244 89Q239 126 205 145
       Q187 165 139 166Q98 161 86 129Q61 125 65 104Q69 94 109 92Z"
       fill="url(#cheek)" stroke="#172f49" stroke-width="6"/>
    <path d="M112 95Q136 82 147 60Q159 46 175 47Q155 58 153 80Q152 98 173 111Q145 113 112 95" fill="#c1dae0"/>
    <ellipse cx="185" cy="98" rx="15" ry="7.8" fill="#ff9780"/>
    """
    bird += SCARF
    bird += group("translate(184 54) rotate(-7)",HAT)
    bird += BILL
    if frame == 5:
        bird += '<path d="M197 85Q207 77 217 85" stroke="#172f49" stroke-width="6" fill="none"/>'
    else:
        bird += group("translate(209 82)",EYE)
    bird += group("translate(172 154) rotate(%.2f)" % (-7.+tilt*3.5),LETTER)
    bird += group("rotate(%.2f 114 120)" % (-7.*sin(phase+.21)),"""
      <path d="M120 100Q95 99 73 119Q53 134 16 121L31 138L14 148Q31 158 67 151Q92 145 123 124Z"
       fill="#{scarf}" stroke="#172f49" stroke-width="5.5"/>
      <path d="M24 146Q62 150 97 126Q68 156 24 146Z" fill="#{fold}"/>
      """)
    bird += group("rotate(%.2f 120 114)" % (-19.+33.*cos(phase+.34)), WING)
    bird += """
      <path d="M126 121Q139 112 146 126L146 139Q135 150 124 140Q116 132 126 121Z"
       fill="#fff6d9" stroke="#172f49" stroke-width="5"/>
    """
    img += group("translate(%.2f %.2f) rotate(%.2f 159 106) scale(.95)" % [8.+4.*tilt,5.-4.*lift,-2.35*tilt],bird)
    return img


static func new_mail() -> String:
    var img := """
    <rect width="320" height="200" fill="url(#morning)"/>
    <path fill="#fff4b3" opacity=".38" d="M160 129L17 0H0V36ZM160 129L85 0H120ZM160 129L217 0H245Z
      M160 129L315 0H320V29ZM160 129L320 97V129ZM160 129L0 110V77Z"/>
    <g fill="#fff7cf" opacity=".83">
       <path d="M0 156Q13 140 29 145Q32 121 59 125Q81 128 84 149Q104 151 110 168L110 200H0Z"/>
       <path d="M320 139Q304 127 279 141Q275 115 252 117Q227 116 226 147L225 200H320Z"/>
    </g>
    <path d="M66 106L145 45Q160 33 175 45L254 106L248 175L71 170Z" fill="#d88759" stroke="#172f49" stroke-width="6"/>
    """
    var left := group("rotate(5 126 122)",WING)
    img += left + group("translate(320 0) scale(-1 1)",left)
    img += """
    <path d="M92 123Q90 42 159 39Q228 41 230 120L206 164H111Z" fill="url(#cheek)" stroke="#172f49" stroke-width="6"/>
    <path d="M97 107Q160 144 223 108L220 132Q163 169 99 132Z" fill="#{scarf}" stroke="#172f49" stroke-width="5"/>
    <path d="M115 87Q126 69 137 84M183 84Q193 69 206 87" fill="none" stroke="#172f49" stroke-width="7"/>
    <ellipse cx="117" cy="100" rx="13" ry="7.8" fill="#ff9677"/>
    <ellipse cx="203" cy="100" rx="13" ry="7.8" fill="#ff9677"/>
    <path d="M141 95Q160 79 179 95Q172 120 160 120Q148 119 141 95Z" fill="#b34132" stroke="#172f49" stroke-width="5"/>
    <path d="M141 94Q160 71 179 94Q161 104 141 94Z" fill="#ffbf39" stroke="#172f49" stroke-width="4"/>
    <path d="M154 113Q161 106 167 113Q161 122 154 113" fill="#ff886b"/>
    """
    img += group("translate(153 50) rotate(-12) scale(.94)",HAT)
    img += """
    <path d="M64 106Q64 99 75 104L160 149L245 104Q256 99 256 106V173Q256 186 241 186H79Q64 186 64 173Z"
       fill="#ffe0a1" stroke="#172f49" stroke-width="6"/>
    <path d="M72 179L138 138L160 149L182 138L248 179Z" fill="#fffbe7"/>
    <path d="M72 179L138 138M248 179L182 138" fill="none" stroke="#bd7956" stroke-width="4"/>
    <path d="M78 110L160 153L243 110" stroke="#fffbed" stroke-width="5" fill="none"/>
    <circle cx="160" cy="154" r="22" fill="#ed553e" stroke="#9b3d36" stroke-width="4.4"/>
    """
    img += sparkle(160,154,1.16)
    for p in [[77,46,1.09],[44,155,1.33],[251,36,1.25],[280,147,1.04],[301,43,.59]]:
        img += sparkle(p[0],p[1],p[2],"fffef0")
    return img


static func sleeping() -> String:
    var img := """
    <rect width="320" height="200" fill="url(#dusk)"/>
    <path d="M0 153Q47 114 82 142L228 157Q272 121 320 140V200H0Z" fill="#272f5b"/>
    <path d="M0 164H320V200H0Z" fill="#515897"/>
    <path d="M14 172H68M266 182h47M0 193H96" stroke="#9393ca" stroke-width="6"/>
    <path d="M54 19C4 21 6 87 52 85Q80 84 87 55C59 70 34 43 54 19Z" fill="#ffdf83"/>
    <path d="M26 53Q26 42 33 36" fill="none" stroke="#fff1b1" stroke-width="4"/>
    """
    for p in [[88,29,.78],[290,57,1.03],[127,38,.45],[56,106,.71],[267,114,.49]]:
        img += sparkle(p[0],p[1],p[2],"fff1bf")
    img += group("translate(233 23) scale(.43)",CLOUD.replace("<path",'<path fill="#858abd"'))
    img += """
    <path d="M44 151Q46 141 64 139H259Q275 143 275 152V165H44Z" fill="#d88d5a" stroke="#172f49" stroke-width="6"/>
    <rect x="48" y="156" width="225" height="24" rx="6" fill="#ffe0a1" stroke="#172f49" stroke-width="5"/>
    <rect x="39" y="175" width="241" height="14" rx="6" fill="#{coat}" stroke="#172f49" stroke-width="5"/>
    <path d="M71 167H202" stroke="#c7805d" stroke-width="3"/>
    <path d="M225 157H248V193L236 185L225 193Z" stroke="#172f49" stroke-width="4" fill="#{scarf}"/>
    <path d="M69 119Q37 106 34 129Q55 145 98 141Z" fill="#355773" stroke="#172f49" stroke-width="6"/>
    <path d="M53 127Q64 69 130 68Q172 64 193 111Q192 148 147 150H80Q54 148 53 127Z"
      fill="#a8c8dd" stroke="#172f49" stroke-width="5.6"/>
    <path d="M129 77Q135 114 196 130Q214 159 188 158L144 151Q110 148 105 115Q103 89 129 77Z"
      stroke="#172f49" stroke-width="6" fill="#{scarf}"/>
    <path d="M175 148Q153 145 142 125Q165 141 176 143Z" fill="#{fold}"/>
    <path d="M137 76Q174 47 214 67Q247 82 243 115Q239 151 202 152Q141 151 136 107Z"
      stroke="#172f49" stroke-width="5.6" fill="url(#cheek)"/>
    <path d="M201 109Q211 120 222 112" fill="none" stroke="#172f49" stroke-width="6"/>
    <ellipse cx="184" cy="123" rx="14" ry="7.5" fill="#f5a386"/>
    <path d="M230 127Q246 116 263 143Q253 157 225 146Z" fill="#ffa343" stroke="#172f49" stroke-width="5"/>
    <path d="M232 137L252 142" stroke="#a65935" stroke-width="3"/>
    """
    img += group("translate(191 73) rotate(16) scale(1.05)",HAT)
    img += """
    <path d="M57 125Q61 98 91 91Q128 82 137 113Q144 135 121 143Q117 155 101 152Q88 157 77 149Q57 150 57 125Z"
      fill="#f6f1de" stroke="#172f49" stroke-width="5"/>
    <path d="M59 119Q72 141 111 139L99 149Q84 156 77 147Q58 146 59 119Z" fill="#9ebdd3"/>
    <path d="M78 146L85 135M104 149L109 140M78 114Q96 121 112 112"
      fill="none" stroke="#6a97b2" stroke-width="4.7"/>
    """
    return img


static func draw(paint: Dictionary, subject: String) -> Image:
    var image := Image.new()
    var svg := (PAPER + subject + "</g></svg>").format(paint)
    var code := image.load_svg_from_string(svg, 3.)
    assert(code == OK, "Invalid vector artwork")
    image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
    return image


func _initialize() -> void:
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
    var keys := "coat edge trim scarf fold sky horizon amber dusk".split(" ")
    for style in NAMES.size():
        var inks: Dictionary = {}
        var colors: PackedStringArray = PALETTE[style].split(" ")
        for i in keys.size():
            inks[keys[i]] = colors[i]
        var film := SpriteFrames.new()
        film.remove_animation("default")
        for state in ["busy","new","stopped"]:
            film.add_animation(state)
            film.set_animation_speed(state, 4.)
            film.set_animation_loop(state, state=="busy")
            for i in (8 if state == "busy" else 1):
                var subject := busy(i) if state == "busy" else new_mail() if state == "new" else sleeping()
                var image := draw(inks,subject)
                film.add_frame(state,ImageTexture.create_from_image(image))
        var path: String = FOLDER + NAMES[style] + ".res"
        var result := ResourceSaver.save(film, path, ResourceSaver.FLAG_COMPRESS)
        if result != OK:
            push_error("Unable to save " + path)
            quit(1)
            return
        print("Illustrated ", path)
    quit()

