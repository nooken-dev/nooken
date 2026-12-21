extends RefCounted
## Phone, corner and computer routes open the same Windows app chooser.
## A computer remembers its launcher. A corner can remember a particular
## browser kind, never a window title, profile, URL or Windows handle.
const APPS={
    "t3":{"title":"T3 Code","badge":"t3","key":"T3","tip":"Choose your T3 Code window    Ctrl + T"},
    "browser":{"title":"Web on PC","badge":"desktop_browser","key":"Browser","tip":"Choose Chrome, Edge or the island browser"},
    "wechat":{"title":"WeChat","badge":"wechat","key":"WeChat","tip":"Choose your WeChat window on this PC"},
}

static func title(kind:Variant)->String:
    if not kind is String:return ""
    if kind=="chrome":return "Chrome"
    if kind=="edge":return "Edge"
    return APPS.get(kind,{}).get("title","")

static func first(machine:Dictionary)->String:
    var kind=machine.get("open_native","")
    if kind is String and kind in APPS:return kind
    return "t3" if machine.get("open_t3",false)==true else ""

static func options(kind:String,computer:="")->Dictionary:
    var params:={}
    if kind!="t3":params.native=kind
    if computer:params.computer=computer
    return params
