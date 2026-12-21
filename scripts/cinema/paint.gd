extends SceneTree
## Six original miniature travel prints, drawn and supersampled offline
## by Godot. The world only loads the chosen framed print.

const TITLES := ["cove", "regatta", "beacon", "blossom", "stillwater", "harvest"]
const PRINT := """
<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360" viewBox="0 0 640 360">
<defs>
  <linearGradient id="sky" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#{blue}"/><stop offset=".49" stop-color="#{haze}"/>
    <stop offset="1" stop-color="#{sun}"/>
  </linearGradient>
  <linearGradient id="bay" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#{foam}"/><stop offset=".68" stop-color="#{sea}"/>
    <stop offset="1" stop-color="#{deep}"/>
  </linearGradient>
  <linearGradient id="falls" x1="0" x2="0" y1="0" y2="1">
    <stop offset="0" stop-color="#f4fff7"/><stop offset=".6" stop-color="#a4e8df"/>
    <stop offset="1" stop-color="#59c9cc"/>
  </linearGradient>
</defs>
<rect width="640" height="360" fill="url(#sky)"/>
<g stroke-linecap="round" stroke-linejoin="round">
"""

var brush := RandomNumberGenerator.new()


func sky(inks: String, sun_x: int, sun_y: int, radius: int, glow: String) -> String:
    var ink: Dictionary
    var palette := inks.split(" ")
    var names := "blue haze sun foam sea deep".split(" ")
    for i in palette.size():
        ink[names[i]] = palette[i]
    var artwork := PRINT.format(ink)
    for k in range(3,0,-1):
        artwork += dot(sun_x,sun_y,float(radius+k*14),glow,.063)
    return artwork + dot(sun_x,sun_y,radius,glow)


func dot(x: float, y: float, r: float, c: String, alpha := 1.) -> String:
    return '<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#%s" opacity="%.3f"/>' % [x,y,r,c,alpha]


func wash(x: float, y: float, scale: float, body: String) -> String:
    return '<g transform="translate(%.1f %.1f) scale(%.3f)">%s</g>' % [x,y,scale,body]


func cloud(x: float, y: float, size: float, color := "fff9d9", alpha := .84) -> String:
    return wash(x,y,size,"""
      <path d="M-99 0Q-92 -7 -73 -8Q-67 -20 -48 -17Q-37 -33 -23 -31
        C-8 -62 31 -51 35 -25Q57 -31 70 -12Q98 -11 112 -4Q42 4 -99 0Z
        M-59 8Q-33 5 -6 9Q-42 14 -59 8ZM70 6Q108 4 142 8Q105 11 70 6Z"
        fill="#%s" opacity="%.2f"/>
    """ % [color,alpha])


func gulls(x: int, y: int, size: float, ink := "225268") -> String:
    var flock := ""
    for p in [[0,0,1.],[39,-23,.72],[75,-10,.52]]:
        flock += wash(p[0],p[1],p[2],'<path d="M-22 -6Q-8 -7 0 0Q6 -13 23 -14Q5 -6 2 6Q-9 -4 -22 -6" fill="#%s"/>'%ink)
    return wash(x,y,size,flock)


func water(y: int, sun_x: int, glow: String, strength := .63) -> String:
    var sea := '<rect y="%d" width="640" height="%d" fill="url(#bay)"/>' % [y,360-y]
    for i in 56:
        var x := brush.randf_range(-15.,635.)
        var h := brush.randf_range(y+2.,359.)
        var w := brush.randf_range(6.,48.)
        sea += '<path d="M%d %dq%d -4 %d 0q-%d 3 -%d 0" fill="#fff9e4" opacity=".18"/>'%[x,h,w*.5,w,w*.4,w]
    for i in 21:
        var extent := brush.randi_range(23,74)*(1.-i*.024)
        var x := sun_x + brush.randf_range(-1.,1.)*(15.+i*1.55)
        var h := y + 4. + i*(357.-y)/21.
        sea += '<path d="M%d %dh%d" stroke="#%s" stroke-width="%.2f" opacity="%.2f"/>' % [
            x - extent*.5,h,extent,glow,brush.randf_range(1.,4.),strength]
    return sea


func fir(x: float, y: float, height: float, tone: String) -> String:
    return wash(x,y,height*.01,"""
      <path fill="#%s" d="M0 -100Q-3 -79 -15 -61L-8 -64Q-14 -50 -20 -44L-11 -46
       Q-14 -37 -25 -30L-15 -32Q-20 -20 -31 -12Q-22 -9 -4 -14L-3 0H4L5 -14
       Q19 -11 28 -12Q19 -18 14 -32L24 -29Q15 -37 10 -48L19 -44Q10 -57 7 -65L14 -62Q6 -76 0 -100Z"/>
    """ % tone)


func pines(a: float, b: float, y1: float, y2: float, height: float, tone: String) -> String:
    var forest := ""
    var lo := a
    while lo < b:
        var y := lerpf(y1,y2,inverse_lerp(a,b,lo))
        forest += fir(lo,y,brush.randf_range(.50,1.21)*height,tone)
        lo += brush.randf_range(.164,.363)*height
    return forest


func house(x: float, y: float, size: float, roof := "df5841", wall := "ffe7b6") -> String:
    return wash(x,y,size,"""
    <path d="M-47 -47V0H37V-50" fill="#985856"/>
    <path d="M-18 0V-51L10 -79L40 -51V0Z" fill="#%s"/>
    <path d="M-44 -65V-86H-32V-65Z" fill="#81524a"/>
    <path d="M-61 -43L-37 -81H11L50 -44H37L10 -68L-13 -43Z" fill="#%s"/>
    <path d="M-61 -43H-13L11 -70L44 -42" fill="none" stroke="#773d3c" stroke-width="5"/>
    <path d="M-21 -72H-4M-32 -61H-21M-14 -78H4" stroke="#ffeea4" stroke-width="3" opacity=".59"/>
    <path d="M-9 0V-24A9 9 0 0 1 9 -24V0Z" fill="#674346"/>
    <path d="M-39 -30H-26V-13H-39Z M17 -30H31V-13H17Z" fill="#ffb738"/>
    <circle cx="10" cy="-47" r="6" fill="#845255"/>
    <path d="M-33 -29V-12M24 -29V-12M-39 -22H-26M17 -22H31" stroke="#fff2b0" stroke-width="2"/>
    """ % [wall,roof])


func flowers(x: float, y: float, width: float, slope: float, colors: Array, count := 21) -> String:
    var meadow := ""
    for i in count:
        var d := brush.randf()*width
        var h := brush.randf_range(7.,25.)
        var px := x + d
        var py := y + d*slope + brush.randf_range(-5.,7.)
        var size := brush.randf_range(.29,.81)
        meadow += '<path d="M%.1f %.1fq-4 -9 1 -%.1f" stroke="#628450" fill="none" stroke-width="2"/>' % [px,py,h]
        var bud := ""
        for j in 5:
            var r := j * TAU / 5.
            bud += dot(4.*cos(r),4.*sin(r),3.5,colors[i%colors.size()])
        meadow += wash(px+1.,py-h,size,bud+dot(0,0,3.1,"ffb43e"))
    return meadow


func cove() -> String:
    var p := sky("2698c7 b8f0e9 ffdf9b 8ae5dc 22b8bc 116993",488,81,47,"ffdf7a")
    p += cloud(138,80,.91) + cloud(16,46,.5) + cloud(583,116,1.26)
    p += """
    <path fill="#86bcd1" d="M0 192L0 120L126 151L222 104L248 119L334 37L368 83L386 72L434 129L478 123L528 176L640 102V216Z"/>
    <path fill="#4c90aa" d="M195 203L280 129L334 37L323 92L351 107L385 73L378 105L450 166L530 198Z"/>
    <path fill="#e1f9e9" d="M294 76L334 37L367 83L342 64L341 80L328 65L315 89L312 68Z"/>
    <path fill="#519b97" d="M0 198Q114 102 240 160Q300 116 361 145Q459 126 505 166Q553 110 640 142V219Z"/>
    """
    p += pines(-7,190,165,181,46,"267d7b") + pines(282,405,171,186,42,"317e7b")
    p += water(194,472,"fffac9")
    p += """
    <path fill="#276472" d="M0 148L124 166L184 176L301 166L383 181L379 203L349 203L344 221L281 224L255 253L176 258L160 248L60 250L0 274Z"/>
    <path fill="#437784" d="M15 147L102 167L142 172L179 178L172 210L148 213L153 230L100 234L90 254L35 244Z
        M264 178L337 174L370 185L334 191L316 218L281 213L264 251L250 235Z"/>
    <path fill="#729a99" d="M75 164L122 170L104 182L86 218L53 215L64 178Z M285 179L326 176L308 184L294 212L279 207Z"/>
    <path fill="#6db05a" d="M0 137Q62 129 118 157Q145 159 187 169L278 161Q338 151 391 181Q356 179 335 186L277 176L170 184L91 173L0 169Z"/>
    <path fill="#b6d962" d="M79 156Q128 151 186 167L292 158Q340 157 379 176Q303 161 271 173L171 178Q143 161 79 156"/>
    <path fill="#c3fff2" d="M162 166Q194 152 221 162L295 164L257 175L187 178Z"/>
    <path fill="url(#falls)" d="M163 172L290 170Q268 169 260 183Q248 205 267 254Q236 273 162 250Q202 179 163 172Z"/>
    <path fill="#effff1" d="M164 173L280 170L250 182L232 179Q225 190 219 202Q217 186 206 181L192 178L185 207Q181 176 164 173"/>
    <path fill="#a9ede3" d="M234 179Q231 221 242 245Q226 217 234 179M200 180Q206 207 187 235Q196 207 200 180"/>
    <path stroke="#fffbe8" stroke-width="4" fill="none" d="M188 184Q193 199 177 222M250 183Q243 209 253 232"/>
    <ellipse cx="217" cy="254" rx="104" ry="13" fill="#76e3d8"/>
    <path fill="#efffe8" d="M124 250Q141 243 152 247Q165 232 178 241Q188 229 202 243Q230 252 240 238Q249 239 259 245Q275 227 286 246Q300 245 305 253L258 256L198 254L173 258Z"/>
    <path stroke="#e4fff2" fill="none" stroke-width="3" d="M156 265H201M241 262H283M207 270H225"/>
    """
    p += pines(513,667,227,165,81,"28756a")
    p += """
    <path fill="#1f7772" d="M366 255Q443 222 500 213Q554 180 640 185V312L473 289Z"/>
    <path fill="#7abc51" d="M377 251Q451 211 503 222Q549 185 640 196V271L569 260Q483 284 377 251"/>
    <path fill="#cfdd68" d="M393 246Q477 209 537 227L609 205L535 258Q456 260 393 246Z"/>
    """
    p += fir(430,236,58,"356e56") + house(494,248,.78) + fir(546,253,97,"215d54")
    p += """
    <path fill="#285861" d="M0 231L37 210L55 237L90 254L143 272L115 286L33 271L0 285Z"/>
    <path fill="#245e51" d="M0 186Q83 227 137 290L100 299L0 276Z
       M640 215Q573 240 541 295Q420 284 341 360H640Z"/>
    <path fill="#609e46" d="M0 332Q119 290 235 360H0ZM413 360Q531 260 640 286V360Z"/>
    <path fill="#9ecb4f" d="M0 344Q112 311 208 360H0ZM465 360Q554 291 640 319V360Z"/>
    """
    p += fir(42,244,159,"194f4b") + fir(98,276,102,"24594b") + fir(607,283,171,"164c4b")
    p += flowers(0,333,178,.2,["fffbe0","ffae74","ffec84"],21)
    p += flowers(465,365,180,-.254,["ffcb58","f7f8dc","ef8782"],22)
    return p + gulls(407,78,.78)


func sail(x: float,y: float,size: float) -> String:
    return wash(x,y,size,"""
    <path d="M0 -144V-10" stroke="#5d3650" stroke-width="5"/>
    <path fill="#dc4542" d="M0 -144L-38 -133L0 -121Z"/>
    <path fill="#ffffdb" d="M-6 -125Q-29 -84 -87 -30L-6 -25Z"/>
    <path fill="#f4bd83" d="M-43 -60Q-25 -49 -14 -46L-15 -27L-61 -30Z"/>
    <path fill="#fff3ba" d="M8 -132Q80 -77 58 -27Q24 -27 8 -23Z"/>
    <path fill="#e7573f" d="M9 -112Q39 -95 51 -78L58 -64Q32 -81 9 -81Z"/>
    <path fill="#402d4a" d="M-98 -24L79 -21L59 -4L-71 1Z"/>
    <path fill="#be4044" d="M-86 -17L69 -16L61 -9L-75 -6Z"/>
    <path stroke="#ffeb9d" stroke-width="4" d="M-114 3L18 4M35 1H92"/>
    """)


func regatta() -> String:
    var p := sky("c06597 ffa77a ffde7a ffd582 ea7265 493581",378,154,82,"fff2a3")
    p += cloud(78,67,.83,"ffd0a0",.69) + cloud(519,99,.9,"ffca95",.75)
    p += """
    <path fill="#ffbc83" d="M0 101Q101 95 139 102L41 106ZM432 139Q498 130 611 138L538 144Z"/>
    <path fill="#d77176" d="M0 168Q80 109 177 157L222 155L289 183L435 188L545 152L640 147V216H0Z"/>
    <path fill="#865075" d="M0 162L41 159L76 131L93 149L115 145L175 193H640V220H0Z
         M395 200Q489 179 507 163Q530 155 575 162L640 119V224Z"/>
    """
    p += water(197,380,"fff2ac",.971)
    p += sail(495,216,.34) + sail(255,270,1.185)
    p += """
    <path d="M0 254L55 234Q64 245 106 253L173 283L117 288L0 305Z" fill="#604063"/>
    <path fill="#302e51" d="M0 241Q75 253 104 297Q179 303 210 329L332 360H0Z
         M640 197L593 220L576 267L539 283L488 297L452 329L357 360H640Z"/>
    <path fill="#824264" d="M0 296Q106 297 219 360H0ZM413 360Q547 306 640 287V360Z"/>
    <path fill="#fb8d64" d="M0 335Q78 299 175 360H0ZM496 360Q568 301 640 319V360Z"/>
    """
    p += fir(44,277,146,"33284f") + fir(93,294,77,"3b2d56")
    p += fir(609,287,202,"31274d") + fir(563,306,116,"392d55")
    p += flowers(11,340,130,.196,["ffecd3","ffcf56","ff9382"],17)
    p += flowers(478,370,169,-.263,["ffecd3","ffcf56"],16)
    return p + gulls(402,87,.98,"5b3b60")


func beacon() -> String:
    var p := sky("182255 57539c d56898 7c7eb6 25547f 143051",421,95,49,"fff9c2")
    for i in 52:
        var x := brush.randf_range(4.,636.)
        var y := brush.randf_range(9.,123.)
        if Vector2(x,y).distance_to(Vector2(421,95)) > 60.:
            p += dot(x,y,brush.randf_range(.6,1.7),"fff8d1",brush.randf_range(.43,.95))
    p += cloud(544,106,.77,"c8c1e1",.5)+cloud(107,66,.64,"aba4d8",.5)
    p += """
    <path d="M201 93L640 11V143L201 101Z" fill="#fff4ad" opacity=".145"/>
    <path fill="#c3cced" d="M335 61L255 88L331 58Z"/>
    <circle cx="335" cy="59" r="4" fill="#fff7d6"/>
    <path fill="#3e407b" d="M0 138L140 171L305 206L426 171L461 178L519 145L539 155L604 119L640 143V255H0Z"/>
    <path fill="#2c376b" d="M345 215L527 187L575 161L603 170L640 162V252H345Z"/>
    """
    p += water(211,421,"fdffce",.84)
    p += """
    <path fill="#24315f" d="M0 231Q75 176 137 190L209 210L231 220L254 236L336 263L303 273L0 284Z
        M640 182L607 195L558 237L485 248L540 259H640Z"/>
    <path fill="#424873" d="M0 182L120 163L241 190L262 216L253 244L197 231L176 286L117 305L0 252Z"/>
    <path fill="#585483" d="M196 209L245 192L258 214L232 216L217 236L197 233Z"/>
    <path fill="#253767" d="M0 181Q74 132 157 161Q225 171 260 205L173 213L134 204L0 216Z"/>
    <path fill="#8278a1" d="M99 169Q189 151 242 194L125 187Z"/>
    """
    p += pines(-8,114,210,184,81,"15274d")
    p += """
    <path fill="#ffeabc" d="M164 186L176 104H202L216 186Z"/>
    <path fill="#a39ac9" d="M198 106H202L216 186H200Z"/>
    <path fill="#dc675d" d="M171 134L207 119L210 139L168 154Z"/>
    <path fill="#673c59" d="M197 186V168Q207 159 208 170V186Z"/>
    <path fill="#132750" d="M166 108H214V114H166Z M173 108V83H207V108Z M164 86L190 67L216 86Z"/>
    <path fill="#e96755" d="M164 85L190 65L216 85Z"/>
    <path d="M190 68V56" stroke="#182747" stroke-width="4"/>
    <circle cx="190" cy="96" r="36" fill="#ffddb1" opacity=".17"/>
    <circle cx="190" cy="96" r="21" fill="#ffcf86" opacity=".39"/>
    <path fill="#ffdf72" d="M177 89H202V105H177Z"/>
    <path fill="#fff7c6" d="M183 89H198V105H183Z"/>
    <path fill="#ffeb87" d="M193 148H200V157H193Z"/>
    <path fill="#182852" d="M0 223L63 248L135 235L152 262L212 272L243 302L326 321L357 360H0Z
         M640 240L580 268L546 314L507 321L441 360H640Z"/>
    """
    p += house(138,191,.547,"b43b54","d8b7b4")
    p += fir(62,252,143,"0f2545") + fir(113,263,71,"172346")
    p += fir(592,318,177,"102246") + fir(525,344,96,"162249")
    for i in 22:
        var x := brush.randf_range(20.,174.)
        p += dot(x,brush.randf_range(298.,370.),brush.randf_range(1.1,3.4),"ffd57d",.84)
    return p


func blossom() -> String:
    var p := sky("8567ad f5bebf ffda98 f8cbb3 b06c9b 5d5087",402,85,48,"fff0bf")
    p += cloud(210,89,1.03) + cloud(560,76,.61)
    p += """
    <path fill="#bd7eac" d="M0 179L136 152L179 120L222 130L310 53L354 101L374 99L477 172L567 108L640 146V217H0Z"/>
    <path fill="#885996" d="M187 167L301 75L310 53L330 97L362 117L368 112L426 160Z"/>
    <path fill="#fde4d7" d="M253 103L310 53L353 101L326 85L331 104L309 81L297 95L290 82Z"/>
    <path fill="#73588c" d="M0 152Q95 105 180 158Q279 118 373 167Q478 128 580 166L640 151V205H0Z"/>
    """
    p += pines(399,519,200,192,31,"664e7c")
    p += water(189,416,"ffe9c4",.79)
    p += """
    <path fill="#f39fb6" d="M144 194Q128 167 178 161Q176 137 212 137Q231 111 260 142Q301 147 298 161Q361 147 365 188Z
        M462 189Q479 155 494 156Q517 139 536 146Q564 128 598 157Q628 146 640 147V186Z"/>
    <path fill="#61567f" d="M0 128Q114 141 234 214L77 255L0 265Z
        M640 149Q557 163 498 206L529 237L640 273Z"/>
    <path d="M171 240Q328 148 512 233L512 250Q345 171 171 258Z" fill="#572f54"/>
    <path d="M171 233Q328 141 512 226M178 213Q330 126 511 208" stroke="#cd493d" stroke-width="7" fill="none"/>
    <path d="M175 237Q334 148 512 230" stroke="#ffad6a" stroke-width="4" fill="none"/>
    <path fill="none" stroke="#713d59" stroke-width="9" d="M231 219V264M464 213V257"/>
    <path d="M223 267H272M245 276H283M427 260H486M409 265H457" stroke="#fff3d3" stroke-width="3"/>
    """
    for j in 11:
        var s := j*.1
        var x := int(173. + s*338.)
        var y := int(233*(1.-s)*(1.-s) + 282.*(1.-s)*s + 226*s*s)
        p += '<path d="M%d %dv-27" stroke="#a63a38" stroke-width="6"/>'%[x,y]
        p += dot(x,y-27,4.3,"ffbf62")
    p += """
    <path fill="#48335d" d="M0 211Q118 167 194 238L131 269Q203 276 281 360H0Z
         M640 153L574 181L514 204L470 251L569 261L502 314L406 360H640Z"/>
    <path d="M17 275Q45 265 48 243Q44 177 73 110Q42 78 16 39L77 85L55 3Q79 15 106 69Q128 58 211 49Q116 75 93 111Q73 173 105 244Q109 263 146 270Q123 266 92 271L86 281L72 270Z" fill="#4a3650"/>
    <path fill="#f8b991" d="M129 270Q194 271 247 316Q195 286 134 283L104 274Z"/>
    """
    # Banks of clustered blossom, sun-washed crowns and drifting petals.
    for q in [[194,31,56],[96,11,80],[19,21,83],[14,104,34],[594,74,55],[636,20,63],[535,99,22]]:
        var x: float=q[0]
        var y: float=q[1]
        var r: float=q[2]
        for i in 36:
            var t := i/36.
            var color := "d95885" if t < .4 else "fd94b0" if t < .76 else "ffc5c3"
            p += dot(x+brush.randf_range(-r,r),y+(.55-t)*r*.95,brush.randf_range(.18,.45)*r,color)
    for i in 32:
        var a := brush.randf_range(11.,622.)
        var b := brush.randf_range(29.,282.)
        p += wash(a,b,brush.randf_range(.46,1.2),'<path d="M-6 1Q-1 -4 5 -2Q2 4 -6 1" fill="#ffd4d8"/>')
    p += flowers(0,307,236,.232,["fff2d5","ed86ae","fa99a6"],27)
    p += flowers(442,366,210,-.36,["ffd4d8","ed86ae","fff3bf"],25)
    return p + gulls(424,120,.58,"794972")


func stillwater() -> String:
    var p := sky("206eac a5dcec f4f2ce 9ccede 377ba1 174966",181,92,43,"fff1ad")
    p += cloud(318,70,.76,"fff8dd") + cloud(71,106,1.2,"e1f0f5")
    p += """
    <path fill="#85b2cf" d="M0 72L97 139L127 117L196 164L275 100L331 158L430 86L473 101L513 60L605 126L640 97V220H0Z"/>
    <path fill="#366b98" d="M68 206L174 121L216 138L309 33L387 104L414 81L462 132L496 123L568 190L606 148L640 159V230H0Z"/>
    <path fill="#73acc9" d="M309 33L296 117L319 166L273 135L258 162L189 155L217 135ZM414 81L403 142L420 160L346 161L387 104Z"/>
    <path fill="#f8faf0" d="M214 137L309 33L388 105L370 102L360 126L331 88L340 116L309 74L292 101L273 92L253 133L246 120Z
        M373 118L414 81L452 120L427 109L418 121L409 101Z"/>
    <path fill="#2f7786" d="M0 130L172 174Q253 167 318 195Q465 113 576 165L640 149V229H0Z"/>
    """
    p += pines(4,229,186,206,48,"255975")
    p += pines(331,642,216,172,41,"1d596c")
    p += water(198,177,"fff3d4",.63)
    p += """
    <path fill="#b3e4ed" opacity=".44" d="M207 215L311 284L403 208L373 209L333 244L343 230L314 258L292 234L264 238Z"/>
    <path stroke="#cae7eb" stroke-width="3" opacity=".44" d="M277 239H334M303 254H364M241 265H291M283 278H340M303 285H319"/>
    <path fill="#19495b" d="M0 157L91 178L137 201L188 216L140 222L0 220Z
        M640 145L525 169L438 219L377 229L484 240L640 224Z"/>
    """
    p += pines(407,651,230,189,65,"164055") + house(486,224,.74,"e85038","f39f49")
    p += """
    <path fill="#9c633b" d="M436 223L556 225L448 238L393 237Z"/>
    <path stroke="#4e4460" stroke-width="6" d="M398 230V249M441 231V247M524 220V235"/>
    <path stroke="#c37856" stroke-width="4" d="M414 244H453M438 252H493M458 259H477"/>
    <path fill="#0e4152" d="M0 233L79 275L119 291L163 291L142 312L242 326L267 360H0Z
        M640 216L565 263L538 304L483 344L452 360H640Z"/>
    <path fill="#a6d9ec" d="M0 240L78 275L110 285L165 295L127 298L91 289L76 293L0 281Z
        M640 216L565 261L553 282L618 258L640 234Z"/>
    <path fill="#f0fffc" d="M0 323Q60 292 125 318L108 323L147 323Q235 327 248 360H0Z
        M640 274L585 300L601 310L561 335L579 336L519 360H640Z"/>
    """
    p += fir(35,332,237,"112f48") + fir(106,313,172,"153d52") + fir(177,349,78,"165364")
    p += fir(579,313,176,"193753") + fir(619,326,231,"122d43")
    return p+gulls(139,84,.77,"274866")


func harvest() -> String:
    var p := sky("259fc5 b7eada fce393 8ecfc8 3097a5 196a7a",490,87,53,"ffeb84")
    p += cloud(130,81,1.44) + cloud(604,114,1.1) + cloud(331,56,.74)
    p += """
    <path fill="#6ba9ad" d="M0 116L59 146L120 120L188 176L231 140L264 153L305 131L388 181L407 172L489 194L640 157V220H0Z"/>
    <path fill="#478280" d="M0 174Q100 119 278 194L336 179L390 198L540 218L512 193L640 141V230H0Z"/>
    """
    p += water(184,496,"fff6c5",.88)
    p += sail(445,219,.381)
    p += """
    <path fill="#46774b" d="M0 174Q90 181 198 167Q308 157 343 191L508 255L640 213V360H0Z"/>
    <path fill="#a3be3e" d="M0 188Q118 169 205 177Q358 166 463 253L584 241L640 230V360H0Z"/>
    <path fill="#f3b63c" d="M0 205Q220 168 348 210Q428 239 492 233Q573 192 640 217V360H0Z"/>
    <path fill="#ffda69" d="M0 218Q140 254 319 228Q528 202 640 263V360H0Z"/>
    <path fill="#e89132" d="M180 360Q285 296 414 270L640 253V360Z"/>
    <path fill="#ffd979" d="M640 279Q525 235 304 329L269 360H640Z"/>
    <path fill="#fff1a7" d="M188 193C30 221 406 194 405 239C406 266 186 280 173 360H321C246 280 460 287 439 232C411 184 118 219 188 193"/>
    <path fill="#efbb66" d="M136 200L156 108H212L229 200Z"/>
    <path fill="#fff6ce" d="M165 200L177 112H208L229 200Z"/>
    <path fill="#8c403e" d="M142 116L182 75L224 116Z"/>
    <path fill="#6d4137" d="M176 200V172Q185 161 194 172V200ZM178 140H192V154H178Z"/>
    """
    for i in 4:
        p += '<g transform="translate(184 111) rotate(%d)">' % (i*90+34)
        p += """
          <path fill="#fff5ca" d="M-16 -94H0V-55H-11Z"/>
          <path d="M1 -97V-6M1 -94H-17L-11 -55H1M-2 -75H-13" stroke="#67453e" stroke-width="4" fill="none"/>
        </g>
        """
    p += dot(184,111,11,"a84e3b")+dot(184,111,5,"ffc761")
    p += house(292,195,.475) + fir(105,202,66,"40603e") + fir(254,190,41,"3e654e")
    p += """
    <path fill="#3d7644" d="M0 245Q132 237 234 331L203 360H0ZM640 261Q482 255 371 360H640Z"/>
    <path fill="#164e3b" d="M0 304Q97 277 206 360H0ZM407 360Q515 292 640 321V360Z"/>
    """
    for i in range(98):
        var x := brush.randf_range(-5.,643.)
        var y := brush.randf_range(230.,359.)
        if (x<289. or x>460.) and (x<182. or x>410. or y<253.):
            p += dot(x,y,brush.randf_range(1.4,4.),"fff9d9" if i%3==0 else "ffb42e",.94)
    p += flowers(0,305,192,.315,["ffc41e","ffea66","fffcbe","ff8238"],24)
    p += flowers(438,363,203,-.31,["ff9237","ffcf28","fffad7"],26)
    return p + gulls(394,102,1.03)


func _initialize() -> void:
    var directory := "res://features/cinema/"
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
    for label in TITLES:
        brush.seed = hash("Bay panorama / " + label)
        var artwork := Image.new()
        var result := artwork.load_svg_from_string(call(label)+"</g></svg>", 3.)
        if result != OK:
            push_error("Unable to draw " + label)
            quit(1)
            return
        artwork.resize(640,360,Image.INTERPOLATE_LANCZOS)
        artwork.convert(Image.FORMAT_RGB8)
        var file: String = directory + label + ".png"
        if artwork.save_png(ProjectSettings.globalize_path(file)) != OK:
            push_error("Unable to write " + file)
            quit(1)
            return
        print("Printed ", file)
    quit()

