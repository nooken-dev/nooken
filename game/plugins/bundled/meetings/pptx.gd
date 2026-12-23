extends RefCounted
## PowerPoint Open XML package. Each slide is the original PNG, with a native
## slide name and speaker notes so it can be presented without Puffin Bay.

const NS := """xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
    xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
    xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    """
const REL := "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
const PACKAGE_REL := "http://schemas.openxmlformats.org/package/2006/relationships"
const SIZE := 'cx="12192000" cy="6858000"' # Widescreen, in English Metric Units.
const GROUP := '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
const COLORS := '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'


static func write(path: String, title: String, slides: Array, images: Array) -> String:
    if path.is_empty() or slides.is_empty() or slides.size() != images.size():
        return L10n.text("Choose a destination and render every slide before exporting.")
    for i in slides.size():
        if not slides[i] is Dictionary or not slides[i].get("title", "") is String \
                or not slides[i].get("notes", "") is String:
            return L10n.text("Check the title and notes on slide %d.") % (i + 1)
        # Godot rendered these PNGs. Check the signature and final IEND chunk
        # without decoding the whole presentation a second time.
        if not images[i] is PackedByteArray or images[i].size() < 45 \
                or images[i].slice(0, 8).hex_encode() != "89504e470d0a1a0a" \
                or images[i].slice(-12).hex_encode() != "0000000049454e44ae426082":
            return L10n.text("Slide %d has no complete PNG image.") % (i + 1)

    # Publish only after the ZIP central directory has been written successfully.
    var destination := ProjectSettings.globalize_path(path)
    var temp := destination + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".tmp"
    var archive := ZIPPacker.new()
    if archive.open(temp) != OK:
        return L10n.text("Could not create the PowerPoint file in this folder.")
    var parts := _parts(title, slides, images)
    var success := true
    for name in parts:
        var data: Variant = parts[name]
        var png := data is PackedByteArray
        archive.compression_level = ZIPPacker.COMPRESSION_NONE if png else ZIPPacker.COMPRESSION_DEFAULT
        if archive.start_file(name) != OK:
            success = false
            break
        var result := archive.write_file(data if png else data.to_utf8_buffer())
        if archive.close_file() != OK or result != OK:
            success = false
            break
    if archive.close() != OK or not success:
        DirAccess.remove_absolute(temp)
        return L10n.text("Could not finish writing the PowerPoint file.")
    # On Windows, Godot deletes the destination before attempting a rename.
    # Keep the previous deck until the replacement has succeeded.
    var backup := temp + ".previous"
    var preserve := OS.get_name() == "Windows" and FileAccess.file_exists(destination)
    if preserve and DirAccess.rename_absolute(destination, backup) != OK:
        DirAccess.remove_absolute(temp)
        return L10n.text("Close the existing PowerPoint file and try again.")
    if DirAccess.rename_absolute(temp, destination) != OK:
        DirAccess.remove_absolute(temp)
        if preserve and DirAccess.rename_absolute(backup, destination) != OK:
            return L10n.text("Export failed. The previous file is at ") + backup
        return L10n.text("Could not save the PowerPoint file at this location.")
    if preserve:
        DirAccess.remove_absolute(backup)
    return ""


static func _escape(value: String) -> String:
    # XML 1.0 forbids most control characters even as numeric entities.
    var text := ""
    for i in value.length():
        var c := value.unicode_at(i)
        if c in [9, 10, 13] or (c >= 32 and c != 0xfffe and c != 0xffff):
            text += value[i]
    return text.xml_escape(true)


static func _rels(links: Array) -> String:
    var xml := '<Relationships xmlns="%s">' % PACKAGE_REL
    for i in links.size():
        var kind: String = links[i][0]
        var uri := PACKAGE_REL + "/metadata/core-properties" if kind == "core" else REL + kind
        xml += '<Relationship Id="rId%d" Type="%s" Target="%s"/>' % [i + 1, uri, links[i][1]]
    return xml + "</Relationships>"


static func _override(path: String, kind: String) -> String:
    return '<Override PartName="/ppt/%s.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.%s+xml"/>' % [path, kind]


static func _parts(title: String, slides: Array, images: Array) -> Dictionary:
    var parts := _masters()
    parts["_rels/.rels"] = _rels([["officeDocument", "ppt/presentation.xml"], ["core", "docProps/core.xml"]])
    parts["docProps/core.xml"] = """<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">
      <dc:title>%s</dc:title><dc:creator>Puffin Bay</dc:creator>
    </cp:coreProperties>""" % _escape(title)
    var types := """<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
      <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
      <Default Extension="xml" ContentType="application/xml"/>
      <Default Extension="png" ContentType="image/png"/>
      <Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>
      <Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>"""
    types += _override("presentation", "presentation.main")
    types += _override("slideMasters/slideMaster1", "slideMaster")
    types += _override("slideLayouts/slideLayout1", "slideLayout")
    types += _override("notesMasters/notesMaster1", "notesMaster")
    var links := [["slideMaster", "slideMasters/slideMaster1.xml"], ["notesMaster", "notesMasters/notesMaster1.xml"]]
    var ids := ""
    for i in slides.size():
        var n := i + 1
        var slide := "slides/slide%d" % n
        var notes := "notesSlides/notesSlide%d" % n
        var image := "media/image%d.png" % n
        links.append(["slide", slide + ".xml"])
        ids += '<p:sldId id="%d" r:id="rId%d"/>' % [256 + i, links.size()]
        types += _override(slide, "slide") + _override(notes, "notesSlide")
        parts["ppt/" + image] = images[i]
        parts["ppt/" + slide + ".xml"] = _slide(slides[i].get("title", L10n.text("Slide %d") % n))
        parts["ppt/slides/_rels/slide%d.xml.rels" % n] = _rels([
            ["slideLayout", "../slideLayouts/slideLayout1.xml"],
            ["image", "../" + image],
            ["notesSlide", "../" + notes + ".xml"],
        ])
        parts["ppt/" + notes + ".xml"] = _notes(slides[i].get("notes", ""))
        parts["ppt/notesSlides/_rels/notesSlide%d.xml.rels" % n] = _rels([
            ["notesMaster", "../notesMasters/notesMaster1.xml"],
            ["slide", "../" + slide + ".xml"],
        ])
    parts["[Content_Types].xml"] = types + "</Types>"
    parts["ppt/_rels/presentation.xml.rels"] = _rels(links)
    parts["ppt/presentation.xml"] = """<p:presentation %s>
      <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>
      <p:notesMasterIdLst><p:notesMasterId r:id="rId2"/></p:notesMasterIdLst>
      <p:sldIdLst>%s</p:sldIdLst>
      <p:sldSz %s type="screen16x9"/><p:notesSz cx="6858000" cy="9144000"/>
    </p:presentation>""" % [NS, ids, SIZE]
    return parts


static func _slide(title: String) -> String:
    var label := _escape(title).replace("\n", "&#10;").replace("\r", "&#13;").replace("\t", "&#9;")
    return """<p:sld %s><p:cSld name="%s"><p:spTree>%s
      <p:pic>
        <p:nvPicPr><p:cNvPr id="2" name="Slide" descr="%s"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>
        <p:blipFill><a:blip r:embed="rId2"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>
        <p:spPr>
          <a:xfrm><a:off x="0" y="0"/><a:ext %s/></a:xfrm>
          <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
        </p:spPr>
      </p:pic>
    </p:spTree></p:cSld></p:sld>""" % [NS, label, GROUP, label, SIZE]


static func _notes(text: String, master := false) -> String:
    var paragraphs := ""
    for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        paragraphs += "<a:p><a:r><a:t>%s</a:t></a:r></a:p>" % _escape(line)
    var shapes := """<p:cSld><p:spTree>%s
      <p:sp>
        <p:nvSpPr><p:cNvPr id="2" name="Slide"/><p:cNvSpPr/><p:nvPr><p:ph type="sldImg"/></p:nvPr></p:nvSpPr>
        <p:spPr><a:xfrm><a:off x="457200" y="457200"/><a:ext cx="5943600" cy="3343275"/></a:xfrm></p:spPr>
      </p:sp>
      <p:sp>
        <p:nvSpPr><p:cNvPr id="3" name="Notes"/><p:cNvSpPr/><p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>
        <p:spPr><a:xfrm><a:off x="457200" y="4251600"/><a:ext cx="5943600" cy="4435200"/></a:xfrm></p:spPr>
        <p:txBody><a:bodyPr/><a:lstStyle/>%s</p:txBody>
      </p:sp>
    </p:spTree></p:cSld>""" % [GROUP, paragraphs]
    if master:
        return "<p:notesMaster %s>%s%s</p:notesMaster>" % [NS, shapes, COLORS]
    return "<p:notes %s>%s</p:notes>" % [NS, shapes]


static func _masters() -> Dictionary:
    var blank := "<p:cSld><p:spTree>%s</p:spTree></p:cSld>" % GROUP
    return {
        "ppt/theme/theme1.xml": _theme(),
        "ppt/slideMasters/slideMaster1.xml": """<p:sldMaster %s>%s%s
          <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
        </p:sldMaster>""" % [NS, blank, COLORS],
        "ppt/slideMasters/_rels/slideMaster1.xml.rels": _rels([
            ["slideLayout", "../slideLayouts/slideLayout1.xml"], ["theme", "../theme/theme1.xml"]]),
        "ppt/slideLayouts/slideLayout1.xml": '<p:sldLayout %s type="blank" preserve="1">%s</p:sldLayout>' % [NS, blank],
        "ppt/slideLayouts/_rels/slideLayout1.xml.rels": _rels([["slideMaster", "../slideMasters/slideMaster1.xml"]]),
        "ppt/notesMasters/notesMaster1.xml": _notes("", true),
        "ppt/notesMasters/_rels/notesMaster1.xml.rels": _rels([["theme", "../theme/theme1.xml"]]),
    }


static func _theme() -> String:
    # DrawingML requires three entries per style list, even on a blank layout.
    var fill := '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    var line := '<a:ln w="12700">%s</a:ln>' % fill
    var effect := "<a:effectStyle><a:effectLst/></a:effectStyle>"
    var fonts := '<a:latin typeface="Arial"/><a:ea typeface=""/><a:cs typeface=""/>'
    return """<a:theme %s name="Puffin Bay"><a:themeElements>
      <a:clrScheme name="Bay">
        <a:dk1><a:srgbClr val="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>
        <a:dk2><a:srgbClr val="2C4545"/></a:dk2><a:lt2><a:srgbClr val="F6F1DF"/></a:lt2>
        <a:accent1><a:srgbClr val="195449"/></a:accent1><a:accent2><a:srgbClr val="EF8354"/></a:accent2>
        <a:accent3><a:srgbClr val="76B3AC"/></a:accent3><a:accent4><a:srgbClr val="F0B441"/></a:accent4>
        <a:accent5><a:srgbClr val="4090AA"/></a:accent5><a:accent6><a:srgbClr val="D16C68"/></a:accent6>
        <a:hlink><a:srgbClr val="145D99"/></a:hlink><a:folHlink><a:srgbClr val="934F86"/></a:folHlink>
      </a:clrScheme>
      <a:fontScheme name="Bay"><a:majorFont>%s</a:majorFont><a:minorFont>%s</a:minorFont></a:fontScheme>
      <a:fmtScheme name="Bay">
        <a:fillStyleLst>%s</a:fillStyleLst><a:lnStyleLst>%s</a:lnStyleLst>
        <a:effectStyleLst>%s</a:effectStyleLst><a:bgFillStyleLst>%s</a:bgFillStyleLst>
      </a:fmtScheme>
    </a:themeElements></a:theme>""" % [NS, fonts, fonts, fill.repeat(3), line.repeat(3), effect.repeat(3), fill.repeat(3)]
