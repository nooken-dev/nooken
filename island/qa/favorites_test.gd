extends "res://qa/ui_test.gd"

var browser
var bookmarks
func transfer(path:String,saving:bool):
    bookmarks.transfer(path,saving)
    for i in 180:
        if not bookmarks.busy:break
        await create_timer(.04).timeout

func exercise():
    await boot()
    browser=game.modules.browser
    bookmarks=browser.bookmarks
    var sample:=""
    for i in 91:sample+="<DT><A HREF=\"https://example.org/page%d?garden=blue&amp;hill=4\">Local garden %d</A>\n"%[i,i+1]
    var path=db.root.path_join("Research.html")
    var out=FileAccess.open(path,FileAccess.WRITE)
    out.store_string("<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<DL><p><DT><H3>Reading</H3><DL><p><DT><H3>Tides</H3><DL><p><DT><A HREF=\"https://example.org/sea\">Marine biology</A></DL></DL>\n<DT><H3>Garden</H3><DL>\n"+sample+"<DT><A HREF=\"javascript:location.reload()\">Script</A><DT><A HREF=\"file:///C:/\">Local</A></DL></DL>")
    out.close()
    game.open("browser",{"panel":"favorites"})
    await transfer(path,false)
    check(db.profiles.stars.size()==92 and browser.state.tabs.is_empty(),"Import 92 links without visiting any")
    if db.profiles.stars.is_empty():
        await done()
        return
    check(db.profiles.stars[0].folder=="Reading / Tides","Nested collections")
    check(db.profiles.stars[1].url.ends_with("?garden=blue&hill=4"),"URL query parameters")
    await transfer(path,false)
    check(db.profiles.stars.size()==92,"Duplicate imports do not duplicate bookmarks")
    bookmarks.toggle()
    await create_timer(.5).timeout
    check(bookmarks.strip.visible and bookmarks.links.get_child_count()==80,"Favorites bar keeps a scrollable shortcut set")
    await capture("favorites")
    bookmarks._select("Reading / Tides")
    await capture("collection")
    check(browser.rail.find_children("*","Label",true,false).any(func(label):return label.text=="Marine biology"),"Collection filter finds the right link")
    check(not browser.rail.find_children("*","Label",true,false).any(func(label):return label.text=="Local garden 1"),"Other collections are hidden")
    browser._rename_favorite(0)
    browser.edit_favorite.text="Sun & tide"
    bookmarks.edit_collection.text="Work <2026>"
    browser._rename_save()
    check(db.profiles.stars.front().title=="Sun & tide" and db.profiles.stars.front().folder=="Work <2026>","Edit the bookmark and its collection")
    var to=db.root.path_join("Backup.html")
    await transfer(to,true)
    var html=FileAccess.get_file_as_string(to)
    check(html.count("<A HREF")==92 and html.contains("Work &lt;2026&gt;") and html.contains("Sun &amp; tide"),"Export parseable HTML with escaped titles")
    await transfer(to,true)
    check(FileAccess.get_file_as_string(to)==html,"Existing file unchanged")
    check(db.prefs("browser").stars.size()==92 and db.prefs("browser").favorites_bar,"Favorites saved to this browser profile")
    var links:Array=db.profiles.stars
    var prior=links[2].duplicate(true)
    browser._rename_favorite(1)
    browser.edit_favorite.text="Spring catch"
    var first=links.pop_front()
    browser._rename_save()
    check(links[0].title=="Spring catch" and links[1]==prior,"Rename follows a favorite when a previous entry disappears")
    browser._rename_favorite(1)
    browser.edit_favorite.text="Never written"
    var original=links.pop_at(1)
    var saved=links.duplicate(true)
    browser._rename_save()
    check(links==saved and browser.side=="favorites","Removing the favorite being edited protects the next entry")
    links.push_front(first)
    browser._rename_favorite(2)
    var intended=links[2].url
    links.push_front(original)
    browser._prioritize()
    check(links[0].url==intended,"Move to top follows the intended URL")
    await done()

