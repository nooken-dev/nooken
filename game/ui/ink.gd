extends RefCounted
## Vector symbols on a 24 px grid. Draw them at 3x so small controls scale cleanly.
const Palette := preload("res://ui/palette.gd")
const Interface := preload("res://ui/interface_theme.gd")
const LINE_GLYPH := &"ink_line_glyph"
const STROKES := {
    # Navigation and actions
    "close": "M6.5 6.2Q11.9 11.2 17.8 17.7M17.8 6.4Q12.3 11.4 6.4 17.9",
    "plus": "M12.1 5.2Q11.8 12 12 18.8M5.2 12Q12.4 12.3 18.8 11.9",
    "minus": "M5 12.1Q11.9 11.9 19 12.1",
    "divider": "M12 4V20",
    "check": "M4.7 12.6L8.7 16.6Q9.4 17.4 10.2 16.5L19.2 7.6",
    "back": "M19.7 12Q13 11.7 4.6 12M10.9 5.8L4.6 12L11 18.3",
    "forward": "M4.3 12Q11 11.7 19.4 12M13.1 5.8L19.4 12L13 18.3",
    "left": "M14.5 5.5L8 12L14.5 18.5",
    "right": "M9.5 5.5L16 12L9.5 18.5",
    "down": "M5.5 9.5L12 16L18.5 9.5",
    "up": "M5.5 14.5L12 8L18.5 14.5",
    "enter": "M19.5 5V10.5A4 4 0 0 1 15.5 14.5H4.5M9.5 9.5L4.5 14.5L9.5 19.5",
    "find": "M16.5 16.5L21 21M18.5 11A7.5 7.5 0 1 1 3.5 11A7.5 7.5 0 0 1 18.5 11Z",
    "reload": "M20 9A8.5 8.5 0 1 0 20 15M20 4.5V9H15.5",
    "more": "M5 12h.1M12 12h.1M19 12h.1",
    "grip": "M9 6h.1M15 6h.1M9 12h.1M15 12h.1M9 18h.1M15 18h.1",
    "help": "M21 12A9 9 0 1 1 3 12A9 9 0 0 1 21 12ZM9.3 9.1A2.8 2.8 0 1 1 13.8 11.3C12.5 12.2 12 12.7 12 14M12 17h.1",
    "error": "M21 12A9 9 0 1 1 3 12A9 9 0 0 1 21 12ZM12 7.5V12.5M12 16.5h.1",
    "power": "M12 3V11M7 5.5A8.5 8.5 0 1 0 17 5.5",
    "lock": "M7.5 10V7.5A4.5 4.5 0 0 1 16.5 7.5V10M5 12A2 2 0 0 1 7 10H17A2 2 0 0 1 19 12V19A2 2 0 0 1 17 21H7A2 2 0 0 1 5 19ZM12 14.5V16.5",
    "eye": "M2.5 12Q6.5 5.5 12 5.5T21.5 12Q17.5 18.5 12 18.5T2.5 12ZM15 12A3 3 0 1 1 9 12A3 3 0 0 1 15 12Z",

    # Launcher, settings, and windows
    "launcher": "M4 12Q12 10.9 20 12L19 17Q18.5 19.5 16 19.5H8Q5.5 19.5 5 17ZM7 11L6 6L10 5L11 10M12 9L13 4L18 5L17 11M11 15H13",
    "settings": "M10 3H14L14.7 5.7L16.7 6.8L19.4 6.1L21.4 9.6L19.4 11.5V12.5L21.4 14.4L19.4 17.9L16.7 17.2L14.7 18.3L14 21H10L9.3 18.3L7.3 17.2L4.6 17.9L2.6 14.4L4.6 12.5V11.5L2.6 9.6L4.6 6.1L7.3 6.8L9.3 5.7ZM15 12A3 3 0 1 1 9 12A3 3 0 0 1 15 12Z",
    "sliders": "M3 6H12M16 6H21M3 12H7M11 12H21M3 18H14M18 18H21M16 6A2 2 0 1 1 12 6A2 2 0 0 1 16 6ZM11 12A2 2 0 1 1 7 12A2 2 0 0 1 11 12ZM18 18A2 2 0 1 1 14 18A2 2 0 0 1 18 18Z",
    "grid": "M4 6A2 2 0 0 1 6 4H8A2 2 0 0 1 10 6V8A2 2 0 0 1 8 10H6A2 2 0 0 1 4 8ZM14 6A2 2 0 0 1 16 4H18A2 2 0 0 1 20 6V8A2 2 0 0 1 18 10H16A2 2 0 0 1 14 8ZM4 16A2 2 0 0 1 6 14H8A2 2 0 0 1 10 16V18A2 2 0 0 1 8 20H6A2 2 0 0 1 4 18ZM14 16A2 2 0 0 1 16 14H18A2 2 0 0 1 20 16V18A2 2 0 0 1 18 20H16A2 2 0 0 1 14 18Z",
    "keyboard": "M3 7A2 2 0 0 1 5 5H19A2 2 0 0 1 21 7V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17ZM7 9.5h.1M12 9.5h.1M17 9.5h.1M7.5 14.5H16.5",
    "full": "M3.5 9V5A1.5 1.5 0 0 1 5 3.5H9M15 3.5H19A1.5 1.5 0 0 1 20.5 5V9M20.5 15V19A1.5 1.5 0 0 1 19 20.5H15M9 20.5H5A1.5 1.5 0 0 1 3.5 19V15",
    "collapse": "M9 3.5V7.5A1.5 1.5 0 0 1 7.5 9H3.5M20.5 9H16.5A1.5 1.5 0 0 1 15 7.5V3.5M15 20.5V16.5A1.5 1.5 0 0 1 16.5 15H20.5M3.5 15H7.5A1.5 1.5 0 0 1 9 16.5V20.5",
    "widget_stack": "M3 11.5A2.5 2.5 0 0 1 5.5 9H14.5A2.5 2.5 0 0 1 17 11.5V16.5A2.5 2.5 0 0 1 14.5 19H5.5A2.5 2.5 0 0 1 3 16.5ZM7 9V7.5A2.5 2.5 0 0 1 9.5 5H18.5A2.5 2.5 0 0 1 21 7.5V12.5A2.5 2.5 0 0 1 18.5 15H17M5.8 15.4H8.5M11 15.4L12.6 13.8L14.2 15.4",
    "window_maximize": "M5 7A2 2 0 0 1 7 5H17A2 2 0 0 1 19 7V17A2 2 0 0 1 17 19H7A2 2 0 0 1 5 17Z",
    "window_restore": "M9 8V6A2 2 0 0 1 11 4H18A2 2 0 0 1 20 6V13A2 2 0 0 1 18 15H16M4 10A2 2 0 0 1 6 8H14A2 2 0 0 1 16 10V18A2 2 0 0 1 14 20H6A2 2 0 0 1 4 18Z",
    "pip": "M8.5 18.5H5A2 2 0 0 1 3 16.5V6A2 2 0 0 1 5 4H19A2 2 0 0 1 21 6V9M12 13A1.5 1.5 0 0 1 13.5 11.5H20A1.5 1.5 0 0 1 21.5 13V18.5A1.5 1.5 0 0 1 20 20H13.5A1.5 1.5 0 0 1 12 18.5Z",
    "launch": "M13 4H20V11M20 4L10.5 13.5M17 13.5V18A2 2 0 0 1 15 20H6A2 2 0 0 1 4 18V9A2 2 0 0 1 6 7H10.5",
    "dwindle": "M3 6A2 2 0 0 1 5 4H19A2 2 0 0 1 21 6V18A2 2 0 0 1 19 20H5A2 2 0 0 1 3 18ZM11 4V20M11 12H21M16 12V20",
    "tiled": "M3 6A2 2 0 0 1 5 4H19A2 2 0 0 1 21 6V18A2 2 0 0 1 19 20H5A2 2 0 0 1 3 18ZM12 4V20M3 12H21",
    "niri": "M3 6A1.5 1.5 0 0 1 4.5 4.5H6.5A1.5 1.5 0 0 1 8 6V13A1.5 1.5 0 0 1 6.5 14.5H4.5A1.5 1.5 0 0 1 3 13ZM11 6A1.5 1.5 0 0 1 12.5 4.5H14.5A1.5 1.5 0 0 1 16 6V13A1.5 1.5 0 0 1 14.5 14.5H12.5A1.5 1.5 0 0 1 11 13ZM21 4.5H20A1 1 0 0 0 19 5.5V13.5A1 1 0 0 0 20 14.5H21M5 19H19M7 17L5 19L7 21M17 17L19 19L17 21",
    "floating": "M5.5 14H5A2 2 0 0 1 3 12V6A2 2 0 0 1 5 4H14A2 2 0 0 1 16 6V6.5M9 12A2 2 0 0 1 11 10H19A2 2 0 0 1 21 12V18A2 2 0 0 1 19 20H11A2 2 0 0 1 9 18Z",
    "split": "M3 6A2 2 0 0 1 5 4H19A2 2 0 0 1 21 6V18A2 2 0 0 1 19 20H5A2 2 0 0 1 3 18ZM12 4V20M6.5 8H8.5M15.5 8H17.5",
    "corner": "M4 6A2 2 0 0 1 6 4H18A2 2 0 0 1 20 6V18A2 2 0 0 1 18 20H6A2 2 0 0 1 4 18ZM4 10H10V4M10 10L15.5 15.5",

    # Files, web, and communication
    "folder": "M3 7A2 2 0 0 1 5 5H9.5L12 7.5H19A2 2 0 0 1 21 9.5V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17ZM3 10.5H21",
    "file": "M6 5A2 2 0 0 1 8 3H13.5L18 7.5V19A2 2 0 0 1 16 21H8A2 2 0 0 1 6 19ZM13.5 3V8H18M9.5 12H14.5M9.5 16H14.5",
    "copy": "M4 14V6A2 2 0 0 1 6 4H14M8 10A2 2 0 0 1 10 8H18A2 2 0 0 1 20 10V18A2 2 0 0 1 18 20H10A2 2 0 0 1 8 18Z",
    "download": "M12 3.5V15M7.5 11L12 15.5L16.5 11M4 16.5V18.5A2 2 0 0 0 6 20.5H18A2 2 0 0 0 20 18.5V16.5",
    "upload": "M12 15.5V4M7.5 8.5L12 4L16.5 8.5M4 16.5V18.5A2 2 0 0 0 6 20.5H18A2 2 0 0 0 20 18.5V16.5",
    "edit": "M4 20L5 15.5L16 4.5A2.1 2.1 0 0 1 19 4.5L19.5 5A2.1 2.1 0 0 1 19.5 8L8.5 19ZM14.5 6L18 9.5",
    "trash": "M4 6.5H20M9 6.5V5A1.5 1.5 0 0 1 10.5 3.5H13.5A1.5 1.5 0 0 1 15 5V6.5M6 6.5L7 18.5A2 2 0 0 0 9 20.5H15A2 2 0 0 0 17 18.5L18 6.5M10 10.5V16.5M14 10.5V16.5",
    "link": "M9.5 14.5L14.5 9.5M8.5 10L10 8.5M14 14L15.5 12.5M13.5 6L15 4.5A3.5 3.5 0 0 1 20 9.5L18.5 11M10.5 18L9 19.5A3.5 3.5 0 0 1 4 14.5L5.5 13",
    "browser": "M21 12A9 9 0 1 1 3 12A9 9 0 0 1 21 12ZM3 12H21M12 3C7 7 7 17 12 21C17 17 17 7 12 3Z",
    "history": "M3.5 11A8.5 8.5 0 1 1 6.2 18.3M3.5 5.5V11H9M12 7.5V12L15 14",
    "pin": "M10 4H14L15 9L18 12V13.5H6V12L9 9ZM12 13.5V21",
    "bookmark": "M6.5 5A1.5 1.5 0 0 1 8 3.5H16A1.5 1.5 0 0 1 17.5 5V20.5L12 17L6.5 20.5Z",
    "heart": "M12 20L5 13.5C-1 7.6 6.5 1.8 12 7.3C17.5 1.8 25 7.6 19 13.5Z",
    "list": "M4 6h.1M9 6H20M4 12h.1M9 12H20M4 18h.1M9 18H20",
    "send": "M3.5 4L21 12L3.5 20L6 12ZM6 12H14",
    "bell": "M4.5 17C6 15.5 6.5 14 6.5 10A5.5 5.5 0 0 1 17.5 10C17.5 14 18 15.5 19.5 17ZM10 20Q12 22 14 20",
    "person": "M15.5 7A3.5 3.5 0 1 1 8.5 7A3.5 3.5 0 0 1 15.5 7ZM4.5 20V18A5 5 0 0 1 9.5 13H14.5A5 5 0 0 1 19.5 18V20Z",
    "agent": "M11 3.5Q12.2 10 18.5 11Q12.2 12 11 18.5Q9.8 12 3.5 11Q9.8 10 11 3.5ZM19.5 14.5V20.5M16.5 17.5H22.5",
    "spark": "M12 3C13 8.7 15.3 11 21 12C15.3 13 13 15.3 12 21C11 15.3 8.7 13 3 12C8.7 11 11 8.7 12 3Z",
    "terminal": "M3 6A2 2 0 0 1 5 4H19A2 2 0 0 1 21 6V18A2 2 0 0 1 19 20H5A2 2 0 0 1 3 18ZM7 9L10 12L7 15M13 15H17",

    # Hardware readings
    "processor": "M8 5H16Q19 5 19 8V16Q19 19 16 19H8Q5 19 5 16V8Q5 5 8 5ZM9 9H15V15H9ZM9 2.5V5M15 2.5V5M9 19V21.5M15 19V21.5M2.5 9H5M2.5 15H5M19 9H21.5M19 15H21.5",
    "memory": "M4 7H20Q21 7 21 8V15Q21 16 20 16H4Q3 16 3 15V8Q3 7 4 7ZM7 10V13M12 10V13M17 10V13M6 16V19M10 16V19M14 16V19M18 16V19",
    "graphics_card": "M4 6H19Q21 6 21 8V14Q21 16 19 16H4M4 4V19M8 16V19H17V16M14 11A3 3 0 1 1 8 11A3 3 0 1 1 14 11ZM17 11H18",
    "disk_drive": "M3 14L5.5 6Q6 5 7 5H17Q18 5 18.5 6L21 14V17Q21 19 19 19H5Q3 19 3 17ZM3 14H21M7 16.5h.1M12 16.5H17",
    "temperature": "M9 13.5V6A3 3 0 1 1 15 6V13.5A4.5 4.5 0 1 1 9 13.5ZM12 9.5V17M18 6H20M18 10H20",

    # Island, devices, and appearance
    "home": "M3 10.5L12 3.5L21 10.5M5.5 9V19Q5.5 20.5 7 20.5H10V15H14V20.5H17Q18.5 20.5 18.5 19V9",
    "island": "M3 17.5Q7 13 12 14Q17 14 21 17.5M4 21Q6 19.5 8 21T12 21T16 21T20 21M13.5 14Q14.5 9.5 11 6.5M11 6.5Q8 4 4 7.5M11 6.5Q10 3.5 7 3M11 6.5Q15 2 19 5M11 6.5Q16 6 18 10",
    "location": "M19 10C19 15 12 21 12 21S5 15 5 10A7 7 0 0 1 19 10ZM14.5 10A2.5 2.5 0 1 1 9.5 10A2.5 2.5 0 0 1 14.5 10Z",
    "work": "M3.5 9.5A2 2 0 0 1 5.5 7.5H18.5A2 2 0 0 1 20.5 9.5V17.5A2 2 0 0 1 18.5 19.5H5.5A2 2 0 0 1 3.5 17.5ZM8.5 7.5V6A2 2 0 0 1 10.5 4H13.5A2 2 0 0 1 15.5 6V7.5M4 12.5Q12 16 20 12.5M12 12.5V15.5",
    "desktop": "M3 6A2 2 0 0 1 5 4H19A2 2 0 0 1 21 6V15A2 2 0 0 1 19 17H5A2 2 0 0 1 3 15ZM12 17V20M8 20H16",
    "laptop": "M5 15.5V6.5A2 2 0 0 1 7 4.5H17A2 2 0 0 1 19 6.5V15.5M3 15.5H21V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17Z",
    "phone": "M6 5.5A2.5 2.5 0 0 1 8.5 3H15.5A2.5 2.5 0 0 1 18 5.5V18.5A2.5 2.5 0 0 1 15.5 21H8.5A2.5 2.5 0 0 1 6 18.5ZM10 6H14M11 18H13",
    "wifi": "M3 8.5Q12 1.5 21 8.5M6 12Q12 7.5 18 12M9 15.5Q12 13.2 15 15.5M12 19h.1",
    "wifi_off": "M3 8.5L4 7.8M9 5.6Q15 4 21 8.5M6 12Q7.2 11 8.4 10.6M14 10Q16 10.5 18 12M9 15.5Q10 14.5 12.5 14.5M12 19h.1M3 3L21 21",
    "bluetooth": "M6 6.5L17.5 17L11.5 21V3L17.5 7L6 17.5",
    "battery_low": "M3 8A2 2 0 0 1 5 6H17A2 2 0 0 1 19 8V16A2 2 0 0 1 17 18H5A2 2 0 0 1 3 16ZM22 10.5V13.5M7 10V14",
    "battery_half": "M3 8A2 2 0 0 1 5 6H17A2 2 0 0 1 19 8V16A2 2 0 0 1 17 18H5A2 2 0 0 1 3 16ZM22 10.5V13.5M7 10V14M11 10V14",
    "battery_charging": "M7 6H5A2 2 0 0 0 3 8V16A2 2 0 0 0 5 18H7M15 6H17A2 2 0 0 1 19 8V16A2 2 0 0 1 17 18H15M22 10.5V13.5M12 5L8 12H14L10 19",
    "battery": "M3 8A2 2 0 0 1 5 6H17A2 2 0 0 1 19 8V16A2 2 0 0 1 17 18H5A2 2 0 0 1 3 16ZM22 10.5V13.5M7 10V14M11 10V14M15 10V14",
    "clock": "M21 12A9 9 0 1 1 3 12A9 9 0 0 1 21 12ZM12 7V12L15.5 14",
    "visor": "M3 10.5A4 4 0 0 1 7 6.5H17A4 4 0 0 1 21 10.5V14A3.5 3.5 0 0 1 17.5 17.5H16Q14.5 17.5 13.5 16.2Q12 14.3 10.5 16.2Q9.5 17.5 8 17.5H6.5A3.5 3.5 0 0 1 3 14ZM6.5 10.5H10M15 10.5h.1M17.5 10.5h.1",
    "bag": "M5 11A4 4 0 0 1 9 7H15A4 4 0 0 1 19 11V18A2 2 0 0 1 17 20H7A2 2 0 0 1 5 18ZM9 7V5A1.5 1.5 0 0 1 10.5 3.5H13.5A1.5 1.5 0 0 1 15 5V7M8 15H16M10 12H14",
    "camera": "M3.5 9.5A2 2 0 0 1 5.5 7.5H8L9.5 5H14.5L16 7.5H18.5A2 2 0 0 1 20.5 9.5V17.5A2 2 0 0 1 18.5 19.5H5.5A2 2 0 0 1 3.5 17.5ZM15.5 13.5A3.5 3.5 0 1 1 8.5 13.5A3.5 3.5 0 0 1 15.5 13.5Z",
    "video_camera": "M5 5.5H13A2.5 2.5 0 0 1 15.5 8V16A2.5 2.5 0 0 1 13 18.5H5A2.5 2.5 0 0 1 2.5 16V8A2.5 2.5 0 0 1 5 5.5ZM15.5 10L20.5 7Q21.5 6.4 21.5 7.7V16.3Q21.5 17.6 20.5 17L15.5 14",
    "photos": "M3 15V5.5A1.5 1.5 0 0 1 4.5 4H16M7 9A1.5 1.5 0 0 1 8.5 7.5H19.5A1.5 1.5 0 0 1 21 9V18.5A1.5 1.5 0 0 1 19.5 20H8.5A1.5 1.5 0 0 1 7 18.5ZM7 17L11 13.5L15 17L17.5 14.5L21 17.5M16.5 11.5h.1",
    "shirt": "M8 4.5L3 7.5L5 12L8 11V20H16V11L19 12L21 7.5L16 4.5Q12 9 8 4.5Z",
    "sun": "M16.5 12A4.5 4.5 0 1 1 7.5 12A4.5 4.5 0 0 1 16.5 12ZM12 2.5V4.5M12 19.5V21.5M2.5 12H4.5M19.5 12H21.5M5.3 5.3L6.7 6.7M17.3 17.3L18.7 18.7M5.3 18.7L6.7 17.3M17.3 6.7L18.7 5.3",
    "moon": "M20.5 15C18.5 20.7 12.4 22.2 7.5 19A8.7 8.7 0 0 1 9.5 3.5C8 10.3 13.7 16.4 20.5 15Z",
    "cloud": "M7 18.5A4.5 4.5 0 0 1 6.7 9.5A5.5 5.5 0 0 1 17.5 10.2A4.2 4.2 0 0 1 17.8 18.5Z",
    "board": "M5 5.5H19A1 1 0 0 1 20 6.5V15A1 1 0 0 1 19 16H5A1 1 0 0 1 4 15V6.5A1 1 0 0 1 5 5.5ZM3 5.5H21M12 3V5.5M12 16V18.5M8 21L12 18.5L16 21M8 12.5L11 9.5L13.5 11.5L16 9",
    "build": "M7 20.5L4 17.5L12 9.5L15 12.5ZM9.5 7L13 3.5H16L21 8.5L17.5 12Q16 13.5 14.5 12Z",
    "paint": "M4.5 5A1.5 1.5 0 0 1 6 3.5H18A1.5 1.5 0 0 1 19.5 5V10.5H4.5ZM4.5 10.5V13A2 2 0 0 0 6.5 15H10V18.5A2 2 0 0 0 14 18.5V15H17.5A2 2 0 0 0 19.5 13V10.5",
    "cube": "M12 3.5L20 7.8V16.2L12 20.5L4 16.2V7.8ZM4 7.8L12 12L20 7.8M12 12V20.5",
    "group": "M3.5 6A2 2 0 0 1 5.5 4H8.5A2 2 0 0 1 10.5 6V9A2 2 0 0 1 8.5 11H5.5A2 2 0 0 1 3.5 9ZM13.5 15A2 2 0 0 1 15.5 13H18.5A2 2 0 0 1 20.5 15V18A2 2 0 0 1 18.5 20H15.5A2 2 0 0 1 13.5 18ZM14.5 6.5H17.5V9M9.5 17.5H6.5V15",
    "pointer": "M5.5 3.5L20 12.5L13.5 14L10 20.5Z",
    "move": "M12 3.5V20.5M3.5 12H20.5M8.5 7L12 3.5L15.5 7M8.5 17L12 20.5L15.5 17M7 8.5L3.5 12L7 15.5M17 8.5L20.5 12L17 15.5",
    "undo": "M9 4.5L4 9.5L9 14.5M4 9.5H14A5 5 0 0 1 14 19.5H11",
    "redo": "M15 4.5L20 9.5L15 14.5M20 9.5H10A5 5 0 0 0 10 19.5H13",
    "rotate": "M4 12A8 8 0 1 1 12 20M4 7.5V12H8.5M10 10H14V14H10Z",
    "turn_axis": "M4 12H20M8 8L4 12L8 16M16 8L20 12L16 16",
    "tilt_axis": "M12 4V20M8 8L12 4L16 8M8 16L12 20L16 16",

    # Playback and sound
    "play": "M7 5L19.5 12L7 19Z",
    "pause": "M8 5.5V18.5M16 5.5V18.5",
    "stop": "M5.5 7.5A2 2 0 0 1 7.5 5.5H16.5A2 2 0 0 1 18.5 7.5V16.5A2 2 0 0 1 16.5 18.5H7.5A2 2 0 0 1 5.5 16.5Z",
    "previous": "M5.5 5.5V18.5M18.5 5.5L9 12L18.5 18.5Z",
    "next": "M18.5 5.5V18.5M5.5 5.5L15 12L5.5 18.5Z",
    "volume": "M3.5 9H7L12 5.5V18.5L7 15H3.5ZM15.5 9Q19 12 15.5 15M18.5 6.5Q24 12 18.5 17.5",
    "mute": "M3.5 9H7L12 5.5V18.5L7 15H3.5ZM16 9L21 14M21 9L16 14",
    "mic": "M8.5 6.5A3.5 3.5 0 0 1 15.5 6.5V11A3.5 3.5 0 0 1 8.5 11ZM5 10.5V11A7 7 0 0 0 19 11V10.5M12 18V21M9 21H15",
    "note": "M8 17V6L20 4V15M8 9L20 7M8 17A3 2.5 0 1 1 2 17A3 2.5 0 0 1 8 17ZM20 15A3 2.5 0 1 1 14 15A3 2.5 0 0 1 20 15Z",
    "eject": "M4.5 14L12 5L19.5 14ZM4.5 19H19.5",
    "repeat": "M4 10V9A3 3 0 0 1 7 6H20M16.5 2.5L20 6L16.5 9.5M20 14V15A3 3 0 0 1 17 18H4M7.5 14.5L4 18L7.5 21.5",
    "captions": "M3 7A2 2 0 0 1 5 5H19A2 2 0 0 1 21 7V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17ZM10 9.5H9A2.5 2.5 0 0 0 9 14.5H10M17 9.5H16A2.5 2.5 0 0 0 16 14.5H17",
    "queue": "M4 6H20M4 11H14M4 16H10M15 14L21 17.5L15 21Z",
    "tracks": "M3.5 10V14M7.75 7V17M12 4V20M16.25 8V16M20.5 10V14",
    "previous10": "M4 3V8H9M4 8A8.5 8.5 0 1 1 4.5 17M8 12L9.5 11V16M16.5 13.5C16.5 10 12.5 10 12.5 13.5S16.5 17 16.5 13.5Z",
    "next10": "M20 3V8H15M20 8A8.5 8.5 0 1 0 19.5 17M8 12L9.5 11V16M16.5 13.5C16.5 10 12.5 10 12.5 13.5S16.5 17 16.5 13.5Z",
    "rewind": "M19 6L10 12L19 18ZM10 6L2 12L10 18Z",
    "fast_forward": "M5 6L14 12L5 18ZM14 6L22 12L14 18Z",

    # Pattern tools
    "brush": "M9 15L17 5Q19 3 21 5Q22.5 6.5 20 9L11 17M9 15C5 13 5 18 3 20Q10 22 11 17Z",
    "fill": "M5 3L11 9M4 13L12 5L19.5 12.5L12.5 19.5Q11 21 9.5 19.5L4 14Q3.5 13.5 4 13ZM5 12H19M20.5 15.5Q16.5 20.5 20.5 21.5Q24.5 20.5 20.5 15.5",
    "erase": "M4.5 15.5Q3 14 4.5 12.5L12 5Q13.5 3.5 15 5L20 10Q21.5 11.5 20 13L13 20H9ZM8 9L16 17M13 20H21",
    "sample": "M5 16L14.5 6.5M7.5 18.5L17 9M5 16L4 20L7.5 18.5M12.5 5L19 11.5M15.5 6.5L18 4Q19.5 2.5 21 4Q22.5 5.5 21 7L18.5 9.5",
    "mirror_x": "M3.5 17.5L8 7V17.5ZM20.5 17.5L16 7V17.5ZM12 4V7M12 10.5V13.5M12 17V20",
    "mirror_y": "M7 3.5L17.5 8H7ZM7 20.5L17.5 16H7ZM4 12H7M10.5 12H13.5M17 12H20",
    "rug": "M4.5 5.5H19.5V18.5H4.5ZM8 3V5.5M12 3V5.5M16 3V5.5M8 18.5V21M12 18.5V21M16 18.5V21M8.5 12L12 9L15.5 12L12 15Z",
    "flag": "M5 21V4M5 5C11 1 15 8 20 5V15C15 18 11 11 5 15",
    "sign": "M4 6.5H20V16.5H4ZM12 3V6.5M8 16.5L6.5 21M16 16.5L17.5 21M7.5 12H16.5",
    "library": "M4 4H9V20H4ZM4 8H9M4 16H9M13 5L17.5 3.5L22 18.5L17.5 20ZM15 10L19 8.8",
    "threads": "M4 5H20M4 19H20M7 5V19M17 5V19M7 9.5L17 7M7 13L17 10.5M7 16.5L17 14",
    "blank": "M4 6A2 2 0 0 1 6 4H18A2 2 0 0 1 20 6V18A2 2 0 0 1 18 20H6A2 2 0 0 1 4 18ZM8 12H16M12 8V16",
    "turn": "M3 10C3 7 8 5.5 12 5.5S21 7 21 10S16 14.5 9 14.5M12.5 11L9 14.5L12.5 18",
}
const STROKE_WIDTHS := {"close": 3.15, "plus": 2.75, "minus": 2.75, "check": 2.8, "more": 3.1,
    "pause": 3.15, "previous10": 1.8, "next10": 1.8, "niri": 1.8, "launcher": 1.95}
const DEFAULT_STROKE := 2.2
# Interface recipes with `layout.controls.badges = "symbol"` draw these generic
# illustrated badges as line symbols. Brand marks, place badges and installed app icons keep their art.
const BADGE_SYMBOLS := {
    "agent": "agent", "agent_apps": "grid", "album": "photos", "all_apps": "grid", "bag": "bag",
    "board": "board", "browser": "browser", "build": "build", "calculator": "keyboard",
    "camera": "camera", "christmas": "spark", "close": "close", "desktop_browser": "browser",
    "devices": "desktop", "drawer": "folder", "editor": "file", "find": "find", "game": "island", "help": "help",
    "keypad": "keyboard", "launcher": "launcher", "mousepad": "file", "phone": "phone",
    "radio": "note", "settings": "settings", "star_chime": "spark", "style": "shirt",
    "terminal": "terminal", "transfers": "download", "travel": "location", "visor": "visor",
    "watch": "clock", "work": "work"
}
static var cache: Dictionary = {}


## A badge drawn as the recipe's `badge_<name>` icon on a rounded tile. The
## recipe colours each tile with the `badge_tiles.<name>` and `badge_ink.<name>`
## roles. Returns null when the recipe has no icon for this badge.
static func badge_tile(name: String) -> Texture2D:
    var path := Interface.icon("badge_" + name)
    if path.is_empty(): return null
    var fill: Variant = Palette.color_value("badge_tiles", name)
    var stroke: Variant = Palette.color_value("badge_ink", name)
    if not fill is Color: fill = Palette.resolve("fog")
    if not stroke is Color: stroke = Palette.resolve("ink", "text")
    var id := "tile:%s:%s:%s:%d" % [name, fill.to_html(), stroke.to_html(), path.hash()]
    if cache.has(id): return cache[id]
    var width: float = Interface.control("icon_stroke", DEFAULT_STROKE)
    var source := ('<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 32 32">' +
        '<rect width="32" height="32" rx="8" fill="#%s"/>' +
        '<path transform="translate(4 4)" fill="none" stroke="#%s" stroke-width="%s"' +
        ' stroke-linecap="round" stroke-linejoin="round" d="%s"/></svg>') % [
            fill.to_html(false), stroke.to_html(false), width, path]
    var image := Image.new()
    if image.load_svg_from_string(source) != OK: return null
    image.generate_mipmaps()
    var texture := ImageTexture.create_from_image(image)
    cache[id] = texture
    return texture


static func line(key: String, paint: Variant = Palette.WHITE, solid := false, centered := false) -> Texture2D:
    var color := Palette.resolve(paint, "text")
    var id := key + color.to_html() + str(solid) + str(centered)
    if cache.has(id): return cache[id]
    var image := Image.new()
    image.load_svg_from_string(svg(key, color, solid))
    if centered:
        var content := image.get_used_rect()
        if content.has_area(): image = image.get_region(content)
    image.generate_mipmaps()
    var texture := ImageTexture.create_from_image(image)
    texture.set_meta(LINE_GLYPH,true)
    cache[id] = texture
    return texture


static func svg(key: String, color: Color, solid := false) -> String:
    var stock_width: float = STROKE_WIDTHS.get(key, DEFAULT_STROKE)
    var stroke_width: float = Interface.control("icon_stroke", stock_width)
    var square: bool = Interface.control("icon_corners", "round") == "square"
    var path := Interface.icon(key)
    if path.is_empty(): path = STROKES.get(key, STROKES.help)
    var hex := "#" + color.to_html(false)
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 24 24">' +
        '<path fill="%s" stroke="%s" fill-opacity="%f" stroke-opacity="%f" stroke-width="%s"' +
        ' stroke-linecap="%s" stroke-linejoin="%s" d="%s"/></svg>') % [
            hex if solid else "none", hex, color.a, color.a, stroke_width,
            "butt" if square else "round", "miter" if square else "round", path,
        ]
