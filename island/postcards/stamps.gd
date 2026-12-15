extends RefCounted
## Three original miniature engravings for the lower corner of the print.
## Keep a 2x raster of each in memory. Neither the photo nor its caption
## becomes part of this cache.

const FRAME=["126764","ae473d","2e406f"]
static var _dies:Dictionary={}

static func texture(index:int)->Texture2D:
    if not _dies.has(index):
        var ink:String=FRAME[index]
        var artwork:String=[SKIPPER,SIGNAL,LANTERN][index]
        var svg="""<svg xmlns="http://www.w3.org/2000/svg" width="240" height="288" viewBox="0 0 240 288" stroke-linecap="round" stroke-linejoin="round">
            <path d="%s" fill="#fff9e6" stroke="#e8d7b9" stroke-width="1.2"/>
            <rect x="14" y="14" width="212" height="260" rx="1" fill="#%s"/>
            <rect x="18.5" y="18.5" width="203" height="251" fill="none" stroke="#fff3cf" stroke-width="1.5"/>
            %s
            <rect x="24" y="24" width="192" height="202" stroke="#fff3cf" fill="none" stroke-width="1.6"/>
            <path d="M30 249l4 -5 4 5-4 5zM202 249l4 -5 4 5-4 5z" fill="#ffdc8d"/>
        </svg>"""%[_perforations(),ink,artwork]
        var image:=Image.new()
        if image.load_svg_from_string(svg,2.)!=OK:return null
        image.fix_alpha_edges()
        _dies[index]=ImageTexture.create_from_image(image)
    return _dies[index]

static func _perforations()->String:
    return "M0 0"+"h3a5 5 0 0 0 10 0h3".repeat(15)+"v3a5 5 0 0 0 0 10v3".repeat(18)\
        +"h-3a5 5 0 0 0 -10 0h-3".repeat(15)+"v-3a5 5 0 0 0 0 -10v-3".repeat(18)+"Z"

# A puffin over the breakwater. Shape the three coloured planes of the bill
# separately so the profile still reads in a small pocket preview.
const SKIPPER="""
<defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#6dcace"/><stop offset=".64" stop-color="#ffefbe"/></linearGradient>
</defs>
<path fill="url(#sky)" d="M24 24H216V226H24Z"/>
<circle cx="74" cy="74" r="32" fill="#ffcf64"/>
<circle cx="74" cy="74" r="26" fill="#ffe080"/>
<g stroke="#fff2bf" stroke-width="3">
    <path d="M74 32v-3M34 71h-5M102 44l6-6M44 42l-4-5"/>
</g>
<g fill="#fff8de">
    <path d="M24 83q6-7 12-5 13-22 28-2 16-4 21 7zM173 51q7-9 14-7 9-15 21-2l8-1v10z"/>
    <path d="M24 95h33q13-6 24 0zM193 87q11-12 23-7v7z"/>
</g>
<path fill="#78b6a4" d="M24 126l18-11 17 4 19-7 33 19 29-4 57-17 19 7v30H24z"/>
<path fill="#308c83" d="M24 125l14-3 22 5 24 13H24zM216 118l-10 5-12-1-25 21h47z"/>
<path fill="#f7e3ba" d="M39 123l2-17h5l2 17z"/>
<path fill="#c3533e" d="M38 106l5-5 5 5zm2 5h7v4h-7z"/>
<path fill="#49c7bd" d="M24 139h192v87H24z"/>
<path fill="#168c91" d="M24 157l45-3 30 5 45-4 29-1 43 4v68H24z"/>
<path fill="#087375" d="M24 184l16 1 39-5 34 4 103-7v49H24z"/>
<g stroke="#bcedcf" fill="none" stroke-width="2.8">
    <path d="M25 140h57M45 147h17m12 0h19M30 161h29m9 0h10M46 179h26m-15-6h32M29 190h11M192 144h23m-9 17h8"/>
</g>
<path fill="#f6f2c9" d="M53 161l-15-1 13-15zm3 1l7-3-8-10z"/>
<path fill="#d15740" d="M37 163h27l-5 5H43z"/>
<path fill="#245157" d="M24 215l15-11 30 3 14-9 35 3 43-5 22 5 33-8v33H24z"/>
<path fill="#85a755" d="M41 207q17-11 42-3l22-6 30 3 26-4 17 3 9-6 29-3v12l-35 3-25-1-42 6-32-1z"/>
<path fill="#425f45" d="M216 187q-10 0-13 11-1-15-9-19l3 17q-8-7-15-5l7 9 27-2z"/>
<path fill="#fcd963" d="M203 184l2-6 5 3-2 6zM190 183l-3-4 4-3 3 3zM75 207l2-5 4 4-3 3z"/>
<path stroke="#cf5a35" stroke-width="7" fill="none" d="M120 181l-3 18M152 182l1 17"/>
<path fill="#f79a31" d="M122 201q-7-15-27-1l7 2-3 3 14-1zm36 0q-3-13-26-3l6 3-3 3 16-1z"/>
<path fill="#142e43" d="M111 107C102 73 118 56 140 54q-2-4-12-7 19-2 27 5l-4-9 15 10 13 4-5 3q15 13 14 38l-3 28 15 44 10 16-26-6c-9 11-30 16-55 12-28-4-43-24-34-46z"/>
<path fill="#cbe6d7" d="M115 108c-1-26 12-42 35-41 22 1 35 15 31 32-3 17-19 19-23 31-10 24 5 37 12 52-25 23-92 6-74-41z"/>
<path fill="#fffae4" d="M115 108c-1-28 18-45 41-38 23 7 29 27 12 39-21 14-29 13-39 25-6-4-10-13-14-26zM117 133q20 9 31 4l7 41c-19 16-65-4-56-30q6-10 18-15z"/>
<path fill="#192f43" d="M183 109l-20 14q-26 22-8 44l10 17 17-3 17 4-5-21-7-33z"/>
<path fill="#275268" d="M173 125q-25 29 7 47l9 4-9-22q-6-7-7-29z"/>
<path fill="none" stroke="#48767b" stroke-width="2.4" d="M167 144q1 12 12 18m-15-7q2 9 12 14"/>
<path fill="#273448" d="M105 93q13-3 20 11l5 18-9 11-19 1-37-2q-1-24 40-39z"/>
<path fill="#ef5838" d="M99 96l9 36-35-2q-5 0-8 3-3-19 34-37z"/>
<path fill="#ffae3b" d="M102 95q15 19 10 38l-7 1q3-19-11-35zm-29 35 30-2-2 4z"/>
<path fill="#fff2c0" d="M111 94q13 15 10 37l-4-1q3-15-10-36z"/>
<path fill="#942f2e" d="M66 130q24-7 59-8l-4 4q-31-1-55 4z"/>
<circle cx="125" cy="124" r="6.6" fill="#ffbd42"/>
<path fill="#fc9d68" d="M131 94q5-14 14-13l6 16-10 10z"/>
<path fill="#284457" d="M133 94l8-11 7 11-5 14z"/>
<circle cx="141" cy="94" r="7.2" fill="#172531"/>
<circle cx="143.4" cy="91.5" r="2.65" fill="white"/>
<ellipse cx="155" cy="108" rx="6.1" ry="3.2" fill="#ffb082"/>
<path fill="none" stroke="#ffeba8" stroke-width="2" d="M48 219l12-5m2 5 5-2m106 1 14-5m-7 9 11-5"/>
"""

# A striped beacon and keeper's cottage at low tide.
const SIGNAL="""
<defs>
    <linearGradient id="rose" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#ee725b"/><stop offset=".55" stop-color="#ffd797"/></linearGradient>
</defs>
<path fill="url(#rose)" d="M24 24H216V226H24Z"/>
<circle cx="158" cy="113" r="45" fill="#ffca68"/>
<circle cx="158" cy="113" r="37" fill="#fff2a6"/>
<g fill="#ffeed1">
    <path d="M24 84q7-4 12-3 10-19 25-5l8-1 17 10H24zM140 48q10-11 21-7 14-17 24-6l13 2 10 11zM190 95q14-10 26-8v8z"/>
    <path d="M24 110l18-5q17-16 37 5zM100 127l17-5q20-12 31 5z"/>
</g>
<path fill="#cc7666" d="M24 130l15-6 79 19 23-7 23 3 26-14 10 1 16-9v34H24z"/>
<path fill="#93506b" d="M24 141l55-1 34 3 19-3 20 5 64-14v22H24z"/>
<path fill="#e97d56" d="M24 147h192v79H24z"/>
<path fill="#f89d55" d="M101 150h93l-18 7-4 5 8 5-28 5 12 4 22 3-38 7 28 5h-74z"/>
<path fill="#ad4b52" d="M24 166l70 12 51 7 71-17v58H24z"/>
<path stroke="#ffdea0" fill="none" stroke-width="3" d="M110 147h100m-58 6h24m-32 6h24m-14 7h28m-26 6h9m-23 7h22m19-5h17m-12-10h19m-27 21h21m-26 6h8m10 6h22"/>
<g stroke="#703248" stroke-width="3.4" fill="none">
    <path d="M118 64q9 2 12 9 6-10 15-9M164 74q6 0 9 5 5-9 11-8M194 62q5 1 7 5l7-6"/>
</g>
<path fill="#793b50" d="M24 159l26-11 32 17 40 7 22 12 14 16 58 18v8H24z"/>
<path fill="#ad5248" d="M24 168l18-5 5 12 12-2 13 8 9 17 4-3 9 6 8 25H24zM109 189l20 5 26 32h-30z"/>
<path fill="#3d4f4a" d="M24 146l10-25 1 13 8-20 9 32 1-9 9 17 6-9 18 18-62 3z"/>
<path fill="#6e884b" d="M24 161c49-10 57-2 79 4l28 7 21 10-17 3-37-11-36-4-20-1-18 5z"/>
<path fill="#ffc65d" d="M24 160l41-3 35 6 27 10-56-7-47 2z"/>
<path fill="#743345" d="M50 160l14-76h30l12 81z"/>
<path fill="#fff3ce" d="M54 159l12-78h25l11 81z"/>
<path fill="#fac17a" d="M81 84l5 78 16 1-10-82z"/>
<path fill="#c6473e" d="M64 93h30l2 16H61zm-5 33h39l2 18-44-1z"/>
<path fill="#a9363b" d="M83 93h11l2 16H84zm2 33h13l2 18H86z"/>
<path fill="#593047" d="M56 78h46l-9 13H65zm7-20h31v19H63z"/>
<path fill="#ffda62" d="M67 61h7v12h-7zm10 0h9v12h-9zm12 0h2v12h-2z"/>
<path fill="#813548" d="M58 58l20-19 21 19z"/>
<path fill="#eb5940" d="M58 58l20-19-6 19z"/>
<path stroke="#603242" stroke-width="3" d="M78 45V33M57 78v-8m43 0v8m-43-8h7m29 0h7M53 78h50"/>
<circle cx="78" cy="34" r="4.2" fill="#ffe783"/>
<path fill="#693243" d="M70 159v-11q4-7 9 0v11zM71 114h5v8h-5zm2-15h5v6h-5z"/>
<path fill="#fff0bb" d="M94 151l14-16 25 7 6 7v20l-45-5z"/>
<path fill="#eaad64" d="M112 145l27 4v20l-27-3z"/>
<path fill="#9a3243" d="M89 151l17-19h24l14 19h-25l-13-13-11 13z"/>
<path fill="#d0473a" d="M106 132h24l14 19h-25z"/>
<path fill="#743444" d="M103 154h6v11h-6zm15 0h5v6h-5zm10 0h5v6h-5z"/>
<path fill="#542d43" d="M24 211l13-20 30 14 12 21H24zm115 15 14-13 22-8 28 21z"/>
<path fill="none" stroke="#ee9363" stroke-width="2.5" d="M47 177l-7 12m26-9-4 13m10-8-2 10m37-9 10 28m-2-26 2 7"/>
"""

# A gaff-rigged cutter passing the last few lit roofs of the bay.
const LANTERN="""
<defs>
    <linearGradient id="dusk" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#263664"/><stop offset=".67" stop-color="#9b9bd1"/></linearGradient>
</defs>
<path fill="url(#dusk)" d="M24 24H216V226H24Z"/>
<path fill="#ffdf89" d="M170 45a30 30 0 1 0 20 42 26 26 0 0 1-20-42z"/>
<path fill="#fff1be" d="M63 38l2 8 8 3-8 2-2 9-2-9-8-2 8-3zm132 10 2 7 6 2-6 2-2 7-2-7-6-2 6-2zM40 91l2 6 6 2-6 1-2 7-2-7-6-1 6-2zm88-44 2 5 5 2-5 1-2 6-2-6-5-1 5-2zm52 60 2 6 7 2-7 2-2 6-2-6-6-2 6-2z"/>
<g fill="#faf1d1">
    <circle cx="42" cy="65" r="2.8"/><circle cx="91" cy="48" r="2"/><circle cx="58" cy="79" r="2"/><circle cx="83" cy="89" r="1.7"/><circle cx="128" cy="32" r="1.6"/><circle cx="203" cy="81" r="2"/><circle cx="128" cy="85" r="1.8"/><circle cx="197" cy="106" r="1.8"/>
</g>
<g fill="#a3b8da"><path d="M24 124l13-3q9-13 24-8l14 11zM150 103l20-5 10 1 19 4zM32 72h31l-15 4z"/></g>
<path fill="#4e5d9c" d="M24 125l7-2 26 16 17-4 29 10 50-5 11-6 14 3 14-12 11 2 13-10v49H24z"/>
<path fill="#283867" d="M24 137l19-2 20 6 29 17h49l50-15 25-11v40H24z"/>
<path fill="#121f4d" d="M24 156l15-15 8 3 8-4 12 14 18 9h67l21-12 15-3 10-10 9 3 9-5v39H24z"/>
<path fill="#f5b55d" d="M32 147h3v4h-3zm6 0h3v4h-3zm8 4h4v4h-4zm8-5h3v4h-3zm135 6h4v4h-4zm9-7h4v4h-4zm7 0h4v4h-4zm-3 9h6v4h-6z"/>
<path fill="#4286b5" d="M24 162h192v64H24z"/>
<path fill="#27487d" d="M24 178l30-6 16 4 31-8 17 10 28-5 38 5 32-4v52H24z"/>
<path fill="#152b55" d="M24 194l41 7 30-5 29 5 48-8 44 2v31H24z"/>
<path stroke="#f5ce76" stroke-width="3" fill="none" d="M141 164h43m-29 6h15m-17 10h24m-35 9h18m23-22h11"/>
<path stroke="#8dc3d8" stroke-width="2.5" fill="none" d="M28 175h16m2-9h16m-9 13h20m110 8h19m-112 13h31m37 5h29m-148 4h25m58 7h20"/>
<path stroke="#15223f" stroke-width="4" d="M97 54v122m-38-17h109"/>
<path fill="#ff845c" d="M97 54q-15 5-31 1l13 9-10 7 28-5z"/>
<path fill="#fff1c8" d="M104 69c4 32 31 45 60 78q-36-8-60 5z"/>
<path fill="#e8b26f" d="M104 135q20-4 48-1l12 13q-34-9-60 5z"/>
<path fill="#fce5a6" d="M90 82c-4 27-15 47-44 76q23-6 44-3z"/>
<path fill="#dd6650" d="M90 115v12H70l7-11zm14-3 31-1 9 11h-40z"/>
<path fill="#ed9764" d="M89 164h37v10H89z"/>
<path fill="#122542" d="M93 166h9v6h-9zm15 0h9v6h-9zm-65 5q65 8 131-2l-26 24H72z"/>
<path fill="#e36a56" d="M43 171q65 5 131-2l-5 6q-63 8-118 3z"/>
<path fill="#f8cf7c" d="M59 184q45 7 102-2l-7 5q-55 9-90 1z"/>
<path fill="none" stroke="#aadad4" stroke-width="3.2" d="M32 190l37 4m7 1h58m3 0 21-3m-65 12 19 1m-45 9h18m102 2h14"/>
"""
