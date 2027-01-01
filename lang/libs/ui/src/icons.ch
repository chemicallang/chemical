// P2.7 built-in vector icon registry. Original simple 24-unit geometry only.
using std::Option;
using std::Result;
using std::string_view;
using std::vector;

@direct_init
public struct IconDef {
    var name : string_view
    var title : string_view
    var viewbox : float
    var path : Path
}

func icon_names() : vector<string_view> {
    var out=vector<string_view>()
    out.push("settings");out.push("search");out.push("home");out.push("chevron-down");out.push("chevron-right");out.push("check");out.push("x");out.push("menu");out.push("user");out.push("bell");out.push("plus");out.push("more-horizontal");out.push("star");out.push("calendar");out.push("chart");out.push("message");out.push("play");out.push("pause");out.push("volume");out.push("folder");out.push("file");out.push("download");out.push("upload");out.push("trash")
    // Appended, never inserted: IconId is positional.
    out.push("chevron-left");out.push("heart");out.push("send");out.push("paperclip");out.push("smile");out.push("more-vertical");out.push("cart");out.push("truck");out.push("shield");out.push("minus");out.push("filter");out.push("archive");out.push("reply");out.push("shuffle");out.push("skip-back");out.push("skip-forward");out.push("repeat");out.push("mute");out.push("lock");out.push("image");out.push("bookmark");out.push("share");out.push("reels");out.push("italic");out.push("bold");out.push("underline");out.push("code");out.push("link")
    // Call/meeting and print glyphs. Still append-only: ids stay positional.
    out.push("microphone");out.push("camera");out.push("phone");out.push("phone-down");out.push("screen-share");out.push("printer")
    // Editor/view glyphs requested by the parity apps. Never reorder: these
    // continue the positional id sequence after "printer".
    out.push("undo");out.push("redo");out.push("eye");out.push("crop");out.push("grid");out.push("list");out.push("plane")
    // Docs-app glyphs: brand mark, theme toggle pair, copy, edit and cloud.
    // Still append-only: these continue the positional id sequence after "plane".
    out.push("github");out.push("sun");out.push("moon");out.push("copy");out.push("pencil");out.push("cloud")
    // Utility and payment glyphs the parity apps needed: a real gear, a
    // refresh arrow, a card and the Apple Pay / PayPal brand marks. Still
    // append-only: these continue the positional id sequence after "cloud".
    out.push("gear");out.push("refresh");out.push("credit-card");out.push("apple-pay");out.push("paypal")
    // Timeline reference set (append-only; ids continue after 76).
    out.push("tl-search")out.push("tl-plus")out.push("tl-minus")out.push("tl-x")out.push("tl-check")out.push("tl-chevron-down")out.push("tl-chevron-left")out.push("tl-chevron-right")out.push("tl-chevrons-up-down")out.push("tl-arrow-up")out.push("tl-arrow-down")out.push("tl-arrow-left")out.push("tl-more")out.push("tl-grip")out.push("tl-moon")out.push("tl-sun")out.push("tl-grid")out.push("tl-list")out.push("tl-pin")out.push("tl-bell")out.push("tl-archive")out.push("tl-trash")out.push("tl-restore")out.push("tl-file-text")out.push("tl-tag")out.push("tl-settings")out.push("tl-cloud-check")out.push("tl-cloud")out.push("tl-refresh")out.push("tl-panel-right")out.push("tl-marker")out.push("tl-link")out.push("tl-list-bullet")out.push("tl-list-ordered")out.push("tl-check-square")out.push("tl-quote")out.push("tl-code")out.push("tl-table")out.push("tl-image")out.push("tl-divider")out.push("tl-undo")out.push("tl-redo")out.push("tl-sparkles")out.push("tl-lightbulb")out.push("tl-calendar")out.push("tl-clock")out.push("tl-repeat")out.push("tl-download")out.push("tl-copy")out.push("tl-file-code")out.push("tl-file-json")out.push("tl-globe")out.push("tl-palette")out.push("tl-type")out.push("tl-sliders")out.push("tl-log-out")out.push("tl-alert")out.push("tl-info")out.push("tl-keyboard")out.push("tl-folder")out.push("tl-sort")
    return out
}
func icon_titles() : vector<string_view> {
    var out=vector<string_view>()
    out.push("Settings");out.push("Search");out.push("Home");out.push("Chevron down");out.push("Chevron right");out.push("Check");out.push("Close");out.push("Menu");out.push("User");out.push("Bell");out.push("Add");out.push("More");out.push("Star");out.push("Calendar");out.push("Chart");out.push("Message");out.push("Play");out.push("Pause");out.push("Volume");out.push("Folder");out.push("File");out.push("Download");out.push("Upload");out.push("Trash")
    out.push("Chevron left");out.push("Heart");out.push("Send");out.push("Attach");out.push("Smile");out.push("More");out.push("Cart");out.push("Truck");out.push("Shield");out.push("Minus");out.push("Filter");out.push("Archive");out.push("Reply");out.push("Shuffle");out.push("Previous");out.push("Next");out.push("Repeat");out.push("Mute");out.push("Lock");out.push("Image");out.push("Bookmark");out.push("Share");out.push("Reels");out.push("Italic");out.push("Bold");out.push("Underline");out.push("Code");out.push("Link")
    out.push("Microphone");out.push("Camera");out.push("Phone");out.push("End call");out.push("Screen share");out.push("Printer")
    out.push("Undo");out.push("Redo");out.push("Show");out.push("Crop");out.push("Grid");out.push("List");out.push("Send")
    out.push("GitHub");out.push("Sun");out.push("Moon");out.push("Copy");out.push("Edit");out.push("Cloud")
    out.push("Gear");out.push("Refresh");out.push("Card");out.push("Apple Pay");out.push("PayPal")
    out.push("Search")out.push("Plus")out.push("Minus")out.push("X")out.push("Check")out.push("Chevron down")out.push("Chevron left")out.push("Chevron right")out.push("Chevrons up down")out.push("Arrow up")out.push("Arrow down")out.push("Arrow left")out.push("More")out.push("Grip")out.push("Moon")out.push("Sun")out.push("Grid")out.push("List")out.push("Pin")out.push("Bell")out.push("Archive")out.push("Trash")out.push("Restore")out.push("File text")out.push("Tag")out.push("Settings")out.push("Cloud check")out.push("Cloud")out.push("Refresh")out.push("Panel right")out.push("Marker")out.push("Link")out.push("List bullet")out.push("List ordered")out.push("Check square")out.push("Quote")out.push("Code")out.push("Table")out.push("Image")out.push("Divider")out.push("Undo")out.push("Redo")out.push("Sparkles")out.push("Lightbulb")out.push("Calendar")out.push("Clock")out.push("Repeat")out.push("Download")out.push("Copy")out.push("File code")out.push("File json")out.push("Globe")out.push("Palette")out.push("Type")out.push("Sliders")out.push("Log out")out.push("Alert")out.push("Info")out.push("Keyboard")out.push("Folder")out.push("Sort")
    out.push("Search")out.push("Plus")out.push("Minus")out.push("X")out.push("Check")out.push("Chevron down")out.push("Chevron left")out.push("Chevron right")out.push("Chevrons up down")out.push("Arrow up")out.push("Arrow down")out.push("Arrow left")out.push("More")out.push("Grip")out.push("Moon")out.push("Sun")out.push("Grid")out.push("List")out.push("Pin")out.push("Bell")out.push("Archive")out.push("Trash")out.push("Restore")out.push("File text")out.push("Tag")out.push("Settings")out.push("Cloud check")out.push("Cloud")out.push("Refresh")out.push("Panel right")out.push("Marker")out.push("Link")out.push("List bullet")out.push("List ordered")out.push("Check square")out.push("Quote")out.push("Code")out.push("Table")out.push("Image")out.push("Divider")out.push("Undo")out.push("Redo")out.push("Sparkles")out.push("Lightbulb")out.push("Calendar")out.push("Clock")out.push("Repeat")out.push("Download")out.push("Copy")out.push("File code")out.push("File json")out.push("Globe")out.push("Palette")out.push("Type")out.push("Sliders")out.push("Log out")out.push("Alert")out.push("Info")out.push("Keyboard")out.push("Folder")out.push("Sort")
    return out
}
func icon_path(commands : vector<PathCommand>) : Path {
    return Path { commands : commands, fill_rule : 0u8 }
}
func icon_id(name : string_view) : u32 {
    var names=icon_names();var i:size_t=0u
    while(i<names.size()){var n=unsafe(names.get_ptr(i)[0]);if(n.equals(&name)){return (i+1u) as u32};i=i+1u}
    return 0u32
}
public func icon_find(name : string_view) : Option<IconId> {
    var id=icon_id(name); if(id==0u32){return Option.None<IconId>()}
    return Option.Some<IconId>(IconId.make(id))
}
public func icon_list() : vector<string_view> { return icon_names() }
public func icon_path_for(id : IconId) : Path { return icon_def_for(id.index()).path }
public func icon_title_for(id : IconId) : string_view {
    var titles=icon_titles();var n=id.index();if(n==0u32 || n as size_t>titles.size()){return "Missing"};return unsafe(titles.get_ptr((n-1u32) as size_t)[0])
}
public func icon_name_for(id : IconId) : string_view {
    var names=icon_names();var n=id.index();if(n==0u32 || n as size_t>names.size()){return "missing"};return unsafe(names.get_ptr((n-1u32) as size_t)[0])
}

// Original 24x24 stroke geometry. The command strings are parsed by
// ui::path_parse, so every shipped icon exercises the same absolute/relative
// M/L/H/V/C/S/Q/T/A/Z parser as user paths.
func icon_svg(id : u32) : string_view {
    if(id==1u32){return "M4 7 H20 M15 4 V10 M4 12 H20 M8 9 V15 M4 17 H20 M14 14 V20"}
    if(id==2u32){return "M4 10 A8 8 0 0 1 20 10 A8 8 0 0 1 4 10 M17 17 L22 22"}
    if(id==3u32){return "M3 12 L12 4 L21 12 M6 10 V20 H18 V10"}
    if(id==4u32){return "M6 9 L12 15 L18 9"}
    if(id==5u32){return "M9 6 L15 12 L9 18"}
    if(id==6u32){return "M4 12 L9 18 L20 6"}
    if(id==7u32){return "M5 5 L19 19 M19 5 L5 19"}
    if(id==8u32){return "M4 7 H20 M4 12 H20 M4 17 H20"}
    if(id==9u32){return "M12 4 A5 5 0 0 1 12 14 A5 5 0 0 1 12 4 M4 21 L6 17 H18 L20 21"}
    if(id==10u32){return "M6 17 L7 9 Q12 2 17 9 L18 17 Z M10 20 H14"}
    if(id==11u32){return "M12 4 V20 M4 12 H20"}
    if(id==12u32){return "M4 12 H6 M11 12 H13 M18 12 H20"}
    if(id==13u32){return "M12 3 L15 9 L21 10 L17 15 L18 21 L12 18 L6 21 L7 15 L3 10 L9 9 Z"}
    if(id==14u32){return "M4 6 H20 V21 H4 Z M4 11 H20 M8 3 V8 M16 3 V8"}
    if(id==15u32){return "M5 20 V12 M12 20 V6 M19 20 V15"}
    if(id==16u32){return "M4 5 H20 V17 H10 L5 21 V17 H4 Z"}
    if(id==17u32){return "M7 4 L20 12 L7 20 Z"}
    if(id==18u32){return "M7 4 H10 V20 H7 Z M14 4 H17 V20 H14 Z"}
    if(id==19u32){return "M4 9 H8 L13 4 V20 L8 15 H4 Z M16 9 L20 15 M20 9 L16 15"}
    if(id==20u32){return "M3 7 H10 L12 9 H21 V19 H3 Z"}
    if(id==21u32){return "M5 3 H14 L19 8 V21 H5 Z M14 3 V8 H19"}
    if(id==22u32){return "M12 3 V16 M6 10 L12 16 L18 10 M4 21 H20"}
    if(id==23u32){return "M12 16 V3 M6 9 L12 3 L18 9 M4 21 H20"}
    if(id==24u32){return "M5 6 H19 M8 6 V3 H16 V6 M6 6 L7 21 H17 L18 6"}
    if(id==25u32){return "M15 6 L9 12 L15 18"}
    if(id==26u32){return "M12 20 C8 17 4 13 4 9 A4 4 0 0 1 12 6 A4 4 0 0 1 20 9 C20 13 16 17 12 20 Z"}
    if(id==27u32){return "M3 11 L21 3 L14 21 L11 13 Z M11 13 L21 3"}
    if(id==28u32){return "M8 12 L14 6 A3 3 0 0 1 18 10 L10 18 A5 5 0 0 1 4 11 L12 3"}
    if(id==29u32){return "M12 3 A9 9 0 1 1 12 21 A9 9 0 1 1 12 3 M8 9 V10 M16 9 V10 M8 14 Q12 18 16 14"}
    if(id==30u32){return "M12 5 V6 M12 11 V12 M12 17 V18"}
    if(id==31u32){return "M3 4 H6 L9 16 H19 L21 7 H7 M8 20 H9 M17 20 H18"}
    if(id==32u32){return "M3 6 H14 V16 H3 Z M14 10 H18 L21 13 V16 H14 M5 19 H7 M16 19 H18"}
    if(id==33u32){return "M12 3 L20 6 V12 C20 17 16 20 12 21 C8 20 4 17 4 12 V6 Z"}
    if(id==34u32){return "M5 12 H19"}
    if(id==35u32){return "M3 5 H21 L14 13 V20 L10 18 V13 Z"}
    if(id==36u32){return "M3 5 H21 V9 H3 Z M5 9 V20 H19 V9 M10 13 H14"}
    if(id==37u32){return "M9 7 L4 12 L9 17 M4 12 H14 A6 6 0 0 1 20 18 V20"}
    if(id==38u32){return "M3 7 H7 L17 17 H21 M3 17 H7 L17 7 H21 M18 4 L21 7 L18 10 M18 14 L21 17 L18 20"}
    if(id==39u32){return "M19 5 V19 L8 12 Z M5 5 V19"}
    if(id==40u32){return "M5 5 V19 L16 12 Z M19 5 V19"}
    if(id==41u32){return "M17 2 L21 6 L17 10 M3 11 V9 A3 3 0 0 1 6 6 H21 M7 22 L3 18 L7 14 M21 13 V15 A3 3 0 0 1 18 18 H3"}
    if(id==42u32){return "M4 9 H8 L13 4 V20 L8 15 H4 Z M16 9 L21 15 M21 9 L16 15"}
    if(id==43u32){return "M6 11 H18 V21 H6 Z M8 11 V7 A4 4 0 0 1 16 7 V11"}
    if(id==44u32){return "M3 5 H21 V19 H3 Z M3 16 L8 11 L12 15 L16 11 L21 16 M15 8 V9"}
    if(id==45u32){return "M6 3 H18 V21 L12 17 L6 21 Z"}
    if(id==46u32){return "M12 3 V15 M8 7 L12 3 L16 7 M5 12 V21 H19 V12"}
    if(id==47u32){return "M4 4 H20 V20 H4 Z M4 9 H20 M8 4 L6 9 M14 4 L12 9 M20 4 L18 9 M11 13 L15 16 L11 19 Z"}
    if(id==48u32){return "M10 4 H18 M6 20 H14 M14 4 L10 20"}
    if(id==49u32){return "M7 4 H13 A4 4 0 0 1 13 12 H7 Z M7 12 H14 A4 4 0 0 1 14 20 H7 Z"}
    if(id==50u32){return "M7 4 V12 A5 5 0 0 0 17 12 V4 M5 21 H19"}
    if(id==51u32){return "M8 7 L3 12 L8 17 M16 7 L21 12 L16 17"}
    if(id==52u32){return "M10 14 A4 4 0 0 0 16 14 L19 11 A4 4 0 0 0 13 5 L11 7 M14 10 A4 4 0 0 0 8 10 L5 13 A4 4 0 0 0 11 19 L13 17"}
    if(id==53u32){return "M9 11 V5 A3 3 0 0 1 15 5 V11 A3 3 0 0 1 9 11 M6 11 A6 6 0 0 0 18 11 M12 17 V20 M8 20 H16"}
    if(id==54u32){return "M3 7 H15 V17 H3 Z M15 11 L21 7 V17 L15 13"}
    if(id==55u32){return "M5 4 L9 8 L7 11 A10 10 0 0 0 13 17 L16 15 L20 19 L17 21 A16 16 0 0 1 3 7 Z"}
    if(id==56u32){return "M4 20 L8 16 L11 18 A10 10 0 0 0 17 12 L15 9 L19 5 L21 8 A16 16 0 0 1 7 21 Z"}
    if(id==57u32){return "M3 4 H21 V17 H3 Z M8 21 H16 M12 17 V21 M12 14 V8 M9 11 L12 8 L15 11"}
    if(id==58u32){return "M7 8 V3 H17 V8 M7 8 H5 V15 H8 M17 8 H19 V15 H16 M8 13 H16 V21 H8 Z M9 17 H15"}
    // Appended editor/view glyphs (ids 59..65).
    if(id==59u32){return "M9 7 L4 12 L9 17 M4 12 H14 A6 6 0 0 1 20 18"}
    if(id==60u32){return "M15 7 L20 12 L15 17 M20 12 H10 A6 6 0 0 0 4 18"}
    if(id==61u32){return "M2 12 C6 5 18 5 22 12 C18 19 6 19 2 12 Z M12 9 A3 3 0 1 1 12 15 A3 3 0 1 1 12 9"}
    if(id==62u32){return "M6 2 V18 H22 M2 6 H18 V22"}
    if(id==63u32){return "M3 3 H10 V10 H3 Z M14 3 H21 V10 H14 Z M3 14 H10 V21 H3 Z M14 14 H21 V21 H14 Z"}
    if(id==64u32){return "M8 6 H21 M8 12 H21 M8 18 H21 M3 6 H4 M3 12 H4 M3 18 H4"}
    if(id==65u32){return "M2 11 L22 3 L15 21 L11 13 Z M11 13 L22 3"}
    // Appended docs-app glyphs (ids 66..71).
    if(id==66u32){return "M5 10 A7 7 0 0 1 19 10 V14 A5 5 0 0 1 14 19 H10 A5 5 0 0 1 5 14 Z M6 7 L9 10 M18 7 L15 10 M9 12 V13 M15 12 V13 M9 16 Q12 18 15 16"}
    if(id==67u32){return "M12 8 A4 4 0 1 1 12 16 A4 4 0 1 1 12 8 M12 2 V4 M12 20 V22 M2 12 H4 M20 12 H22 M4.9 4.9 L6.3 6.3 M17.7 17.7 L19.1 19.1 M19.1 4.9 L17.7 6.3 M6.3 17.7 L4.9 19.1"}
    if(id==68u32){return "M20 14 A8 8 0 1 1 10 4 A8 8 0 0 0 20 14 Z"}
    if(id==69u32){return "M9 9 H20 V20 H9 Z M15 9 V4 H4 V15 H9"}
    if(id==70u32){return "M4 20 L4.5 15.5 L15 5 L19 9 L8.5 19.5 Z M13 7 L17 11 M4.5 15.5 L8.5 19.5"}
    if(id==71u32){return "M5 18 H19 A4 4 0 0 0 19 10 A6 6 0 0 0 8 11 A4 4 0 0 0 5 18 Z"}
    // Appended utility/payment glyphs (ids 72..76).
    if(id==72u32){return "M 21.36 10.35 L 21.36 13.65 L 18.28 14.6 L 19.78 17.45 L 17.45 19.78 L 14.6 18.28 L 13.65 21.36 L 10.35 21.36 L 9.4 18.28 L 6.55 19.78 L 4.22 17.45 L 5.72 14.6 L 2.64 13.65 L 2.64 10.35 L 5.72 9.4 L 4.22 6.55 L 6.55 4.22 L 9.4 5.72 L 10.35 2.64 L 13.65 2.64 L 14.6 5.72 L 17.45 4.22 L 19.78 6.55 L 18.28 9.4 Z M 15.5 12 L 15.23 10.66 L 14.47 9.53 L 13.34 8.77 L 12 8.5 L 10.66 8.77 L 9.53 9.53 L 8.77 10.66 L 8.5 12 L 8.77 13.34 L 9.53 14.47 L 10.66 15.23 L 12 15.5 L 13.34 15.23 L 14.47 14.47 L 15.23 13.34 Z"}
    if(id==73u32){return "M 18.13 6.86 L 19.16 8.43 L 19.79 10.2 L 20 12.07 L 19.76 13.94 L 19.1 15.69 L 18.04 17.25 L 16.65 18.51 L 15 19.42 L 13.18 19.91 L 11.3 19.97 L 9.46 19.59 L 7.76 18.78 L 6.29 17.61 L 5.14 16.12 L 4.37 14.41 L 4.02 12.56 L 4.11 10.68 L 4.64 8.87 L 5.57 7.24 L 6.86 5.87 L 8.46 7.79 L 7.58 8.73 L 6.94 9.85 L 6.58 11.09 L 6.51 12.38 L 6.75 13.65 L 7.29 14.83 L 8.08 15.86 L 9.09 16.66 L 10.25 17.22 L 11.52 17.48 L 12.81 17.44 L 14.06 17.1 L 15.19 16.48 L 16.15 15.61 L 16.88 14.54 L 17.34 13.33 L 17.5 12.05 L 17.36 10.76 L 16.92 9.55 L 16.21 8.46 Z M 6.86 5.87 L 11.11 3.94 L 8.46 7.79 Z"}
    if(id==74u32){return "M 19.5 5 L 20.46 5.19 L 21.27 5.73 L 21.81 6.54 L 22 7.5 L 22 16.5 L 21.81 17.46 L 21.27 18.27 L 20.46 18.81 L 19.5 19 L 4.5 19 L 3.54 18.81 L 2.73 18.27 L 2.19 17.46 L 2 16.5 L 2 7.5 L 2.19 6.54 L 2.73 5.73 L 3.54 5.19 L 4.5 5 Z M 5.5 7 L 4.93 7.11 L 4.44 7.44 L 4.11 7.93 L 4 8.5 L 4 15.5 L 4.11 16.07 L 4.44 16.56 L 4.93 16.89 L 5.5 17 L 18.5 17 L 19.07 16.89 L 19.56 16.56 L 19.89 16.07 L 20 15.5 L 20 8.5 L 19.89 7.93 L 19.56 7.44 L 19.07 7.11 L 18.5 7 Z M 4 10 L 20 10 L 20 12 L 4 12 Z"}
    if(id==75u32){return "M 10 18 L 8.96 17.8 L 8 17.2 L 7.17 16.24 L 6.54 15 L 6.14 13.55 L 6 12 L 6.14 10.45 L 6.54 9 L 7.17 7.76 L 8 6.8 L 8.96 6.2 L 10 6 L 14 6 L 15.04 6.2 L 16 6.8 L 16.83 7.76 L 17.46 9 L 17.86 10.45 L 18 12 L 17.86 13.55 L 17.46 15 L 16.83 16.24 L 16 17.2 L 15.04 17.8 L 14 18 Z M 16.1 4.7 L 16.4 5.09 L 16.5 5.5 L 16.4 5.91 L 16.1 6.3 L 15.62 6.63 L 15 6.89 L 14.28 7.05 L 13.5 7.1 L 12.72 7.05 L 12 6.89 L 11.38 6.63 L 10.9 6.3 Z"}
    if(id==76u32){return "M 6 3 L 14 3 L 18 5 L 19 9 L 17 13 L 13 14 L 11 14 L 10 21 L 6 21 Z M 15 7 L 16 9 L 14 11 L 10 11 L 10 7 Z"}
    if(id==77u32){return "M 4 11 A 7 7 0 1 0 18 11 A 7 7 0 1 0 4 11 Z M 20 20 L 16.7 16.7"}
    if(id==78u32){return "M 12 5 L 12 19 M 5 12 L 19 12"}
    if(id==79u32){return "M 5 12 L 19 12"}
    if(id==80u32){return "M 6 6 L 18 18 M 18 6 L 6 18"}
    if(id==81u32){return "M 5 12.5 L 9.5 17 L 19 7"}
    if(id==82u32){return "M 6 9 L 12 15 L 18 9"}
    if(id==83u32){return "M 15 6 L 9 12 L 15 18"}
    if(id==84u32){return "M 9 6 L 15 12 L 9 18"}
    if(id==85u32){return "M 7 15 L 12 20 L 17 15 M 7 9 L 12 4 L 17 9"}
    if(id==86u32){return "M 12 19 L 12 5 M 6 11 L 12 5 L 18 11"}
    if(id==87u32){return "M 12 5 L 12 19 M 6 13 L 12 19 L 18 13"}
    if(id==88u32){return "M 19 12 L 5 12 M 11 6 L 5 12 L 11 18"}
    if(id==89u32){return "M 3.6 12 A 1.4 1.4 0 1 0 6.4 12 A 1.4 1.4 0 1 0 3.6 12 Z M 10.6 12 A 1.4 1.4 0 1 0 13.4 12 A 1.4 1.4 0 1 0 10.6 12 Z M 17.6 12 A 1.4 1.4 0 1 0 20.4 12 A 1.4 1.4 0 1 0 17.6 12 Z"}
    if(id==90u32){return "M 7.7 6 A 1.3 1.3 0 1 0 10.3 6 A 1.3 1.3 0 1 0 7.7 6 Z M 13.7 6 A 1.3 1.3 0 1 0 16.3 6 A 1.3 1.3 0 1 0 13.7 6 Z M 7.7 12 A 1.3 1.3 0 1 0 10.3 12 A 1.3 1.3 0 1 0 7.7 12 Z M 13.7 12 A 1.3 1.3 0 1 0 16.3 12 A 1.3 1.3 0 1 0 13.7 12 Z M 7.7 18 A 1.3 1.3 0 1 0 10.3 18 A 1.3 1.3 0 1 0 7.7 18 Z M 13.7 18 A 1.3 1.3 0 1 0 16.3 18 A 1.3 1.3 0 1 0 13.7 18 Z"}
    if(id==91u32){return "M 20 14.5 A 8.5 8.5 0 0 1 9.5 4 A 8.5 8.5 0 1 0 20 14.5 Z"}
    if(id==92u32){return "M 8 12 A 4 4 0 1 0 16 12 A 4 4 0 1 0 8 12 Z M 12 2.5 L 12 4.5 M 12 19.5 L 12 21.5 M 4.9 4.9 L 6.3 6.3 M 17.7 17.7 L 19.1 19.1 M 2.5 12 L 4.5 12 M 19.5 12 L 21.5 12 M 4.9 19.1 L 6.3 17.7 M 17.7 6.3 L 19.1 4.9"}
    if(id==93u32){return "M 4.6 3 L 8.9 3 A 1.6 1.6 0 0 1 10.5 4.6 L 10.5 8.9 A 1.6 1.6 0 0 1 8.9 10.5 L 4.6 10.5 A 1.6 1.6 0 0 1 3 8.9 L 3 4.6 A 1.6 1.6 0 0 1 4.6 3 Z M 15.1 3 L 19.4 3 A 1.6 1.6 0 0 1 21 4.6 L 21 8.9 A 1.6 1.6 0 0 1 19.4 10.5 L 15.1 10.5 A 1.6 1.6 0 0 1 13.5 8.9 L 13.5 4.6 A 1.6 1.6 0 0 1 15.1 3 Z M 4.6 13.5 L 8.9 13.5 A 1.6 1.6 0 0 1 10.5 15.1 L 10.5 19.4 A 1.6 1.6 0 0 1 8.9 21 L 4.6 21 A 1.6 1.6 0 0 1 3 19.4 L 3 15.1 A 1.6 1.6 0 0 1 4.6 13.5 Z M 15.1 13.5 L 19.4 13.5 A 1.6 1.6 0 0 1 21 15.1 L 21 19.4 A 1.6 1.6 0 0 1 19.4 21 L 15.1 21 A 1.6 1.6 0 0 1 13.5 19.4 L 13.5 15.1 A 1.6 1.6 0 0 1 15.1 13.5 Z"}
    if(id==94u32){return "M 8.5 6 L 20.5 6 M 8.5 12 L 20.5 12 M 8.5 18 L 20.5 18 M 2.9 6 A 1.1 1.1 0 1 0 5.1 6 A 1.1 1.1 0 1 0 2.9 6 Z M 2.9 12 A 1.1 1.1 0 1 0 5.1 12 A 1.1 1.1 0 1 0 2.9 12 Z M 2.9 18 A 1.1 1.1 0 1 0 5.1 18 A 1.1 1.1 0 1 0 2.9 18 Z"}
    if(id==95u32){return "M 12 17.5 L 12 22 M 9 10.7 L 9 6 A 1 1 0 0 1 10 5 L 14 5 A 1 1 0 0 1 15 6 L 15 10.7 L 17.2 13.5 L 17.2 15 L 6.8 15 L 6.8 13.5 L 9 10.7 Z"}
    if(id==96u32){return "M 18 8.5 A 6 6 0 0 0 6 8.5 C 6 14.5 3.5 15.5 3.5 15.5 L 20.5 15.5 C 20.5 15.5 18 14.5 18 8.5 Z M 10.2 19.5 A 2 2 0 0 0 13.8 19.5"}
    if(id==97u32){return "M 4.6 3.5 L 19.4 3.5 A 1.6 1.6 0 0 1 21 5.1 L 21 6.9 A 1.6 1.6 0 0 1 19.4 8.5 L 4.6 8.5 A 1.6 1.6 0 0 1 3 6.9 L 3 5.1 A 1.6 1.6 0 0 1 4.6 3.5 Z M 5 8.5 L 5 19 A 1.5 1.5 0 0 0 6.5 20.5 L 17.5 20.5 A 1.5 1.5 0 0 0 19 19 L 19 8.5 M 10 13 L 14 13"}
    if(id==98u32){return "M 4 7 L 20 7 M 9.5 7 L 9.5 5.2 A 1.2 1.2 0 0 1 10.7 4 L 13.3 4 A 1.2 1.2 0 0 1 14.5 5.2 L 14.5 7 M 6.5 7 L 7.3 19 A 1.5 1.5 0 0 0 8.8 20.4 L 15.2 20.4 A 1.5 1.5 0 0 0 16.7 19 L 17.5 7 M 10 11 L 10 16.5 M 14 11 L 14 16.5"}
    if(id==99u32){return "M 3.5 12 A 8.5 8.5 0 1 0 6.3 5.7 L 3.5 8 M 3.5 3.5 L 3.5 8 L 8 8"}
    if(id==100u32){return "M 14 3 L 7 3 A 2 2 0 0 0 5 5 L 5 19 A 2 2 0 0 0 7 21 L 17 21 A 2 2 0 0 0 19 19 L 19 8 L 14 3 Z M 14 3 L 14 8 L 19 8 M 8.5 13 L 15.5 13 M 8.5 17 L 13 17"}
    if(id==101u32){return "M 20.6 13.4 L 12.4 21.6 A 2 2 0 0 1 9.6 21.6 L 3 15 L 3 3 L 15 3 L 20.6 8.6 A 2 2 0 0 1 20.6 11.4 Z M 6.2 7.5 A 1.3 1.3 0 1 0 8.8 7.5 A 1.3 1.3 0 1 0 6.2 7.5 Z"}
    if(id==102u32){return "M 9 12 A 3 3 0 1 0 15 12 A 3 3 0 1 0 9 12 Z M 19.4 15 A 1.7 1.7 0 0 0 19.74 16.87 L 19.8 16.93 A 2 2 0 1 1 16.97 19.76 L 16.91 19.7 A 1.7 1.7 0 0 0 15.04 19.36 A 1.7 1.7 0 0 0 14.04 20.91 L 14.04 21 A 2 2 0 1 1 10.04 21 L 10.04 20.91 A 1.7 1.7 0 0 0 8.93 19.36 A 1.7 1.7 0 0 0 7.06 19.7 L 7 19.76 A 2 2 0 1 1 4.17 16.93 L 4.23 16.87 A 1.7 1.7 0 0 0 4.57 15 A 1.7 1.7 0 0 0 3.02 14 L 3 14 A 2 2 0 1 1 3 10 L 3.09 10 A 1.7 1.7 0 0 0 4.64 8.89 A 1.7 1.7 0 0 0 4.3 7.02 L 4.24 6.96 A 2 2 0 1 1 7.07 4.13 L 7.13 4.19 A 1.7 1.7 0 0 0 9 4.53 L 9.01 4.53 A 1.7 1.7 0 0 0 10.01 2.98 L 10.01 3 A 2 2 0 1 1 14.01 3 L 14.01 3.09 A 1.7 1.7 0 0 0 15.01 4.64 A 1.7 1.7 0 0 0 16.88 4.3 L 16.94 4.24 A 2 2 0 1 1 19.77 7.07 L 19.71 7.13 A 1.7 1.7 0 0 0 19.37 9 L 19.37 9.01 A 1.7 1.7 0 0 0 20.92 10.01 L 21 10.01 A 2 2 0 1 1 21 14.01 L 20.91 14.01 A 1.7 1.7 0 0 0 19.4 15.01 Z"}
    if(id==103u32){return "M 17.5 19 L 7 19 A 4.5 4.5 0 0 1 6.4 10.04 A 6 6 0 0 1 18 9.5 A 4.75 4.75 0 0 1 17.5 19 Z M 9 14.2 L 11.2 16.4 L 15.5 11.7"}
    if(id==104u32){return "M 17.5 19 L 7 19 A 4.5 4.5 0 0 1 6.4 10.04 A 6 6 0 0 1 18 9.5 A 4.75 4.75 0 0 1 17.5 19 Z"}
    if(id==105u32){return "M 20 11 A 8 8 0 0 0 5.7 6.8 L 4 8.5 M 4 4 L 4 8.5 L 8.5 8.5 M 4 13 A 8 8 0 0 0 18.3 17.2 L 20 15.5 M 20 20 L 20 15.5 L 15.5 15.5"}
    if(id==106u32){return "M 5.6 4 L 18.4 4 A 2.6 2.6 0 0 1 21 6.6 L 21 17.4 A 2.6 2.6 0 0 1 18.4 20 L 5.6 20 A 2.6 2.6 0 0 1 3 17.4 L 3 6.6 A 2.6 2.6 0 0 1 5.6 4 Z M 15 4 L 15 20"}
    if(id==107u32){return "M 12.5 3.5 L 6.2 9.8 L 10 13.6 L 16.3 7.3 L 12.5 3.5 Z M 6.2 9.8 L 4.3 17 L 10.7 14.6 M 13 20.5 L 20.5 20.5"}
    if(id==108u32){return "M 10 13 A 5 5 0 0 0 17.5 13.5 L 20.5 10.5 A 5 5 0 0 0 13.5 3.5 L 11.8 5.2 M 14 11 A 5 5 0 0 0 6.5 10.5 L 3.5 13.5 A 5 5 0 0 0 10.5 20.5 L 12.2 18.8"}
    if(id==109u32){return "M 9 6 L 21 6 M 9 12 L 21 12 M 9 18 L 21 18 M 2.8 6 A 1.2 1.2 0 1 0 5.2 6 A 1.2 1.2 0 1 0 2.8 6 Z M 2.8 12 A 1.2 1.2 0 1 0 5.2 12 A 1.2 1.2 0 1 0 2.8 12 Z M 2.8 18 A 1.2 1.2 0 1 0 5.2 18 A 1.2 1.2 0 1 0 2.8 18 Z"}
    if(id==110u32){return "M 10 6 L 21 6 M 10 12 L 21 12 M 10 18 L 21 18 M 4 4.5 L 5.2 4.5 L 5.2 8.5 M 4 8.5 L 6.4 8.5 M 4 14.2 C 4 13.2 6 13.1 6 14.1 C 6 14.9 4 15.5 4 16.6 L 6.2 16.6"}
    if(id==111u32){return "M 7.2 3 L 16.8 3 A 4.2 4.2 0 0 1 21 7.2 L 21 16.8 A 4.2 4.2 0 0 1 16.8 21 L 7.2 21 A 4.2 4.2 0 0 1 3 16.8 L 3 7.2 A 4.2 4.2 0 0 1 7.2 3 Z M 8 12.4 L 11 15.4 L 16.5 9.4"}
    if(id==112u32){return "M 9.5 7 C 6.5 8 5 10.3 5 13.5 L 5 17 L 10 17 L 10 12 L 7.6 12 C 7.8 10.4 8.6 9.3 10.2 8.7 L 9.5 7 Z M 18.5 7 C 15.5 8 14 10.3 14 13.5 L 14 17 L 19 17 L 19 12 L 16.6 12 C 16.8 10.4 17.6 9.3 19.2 8.7 L 18.5 7 Z"}
    if(id==113u32){return "M 9 8 L 5 12 L 9 16 M 15 8 L 19 12 L 15 16"}
    if(id==114u32){return "M 5.6 4.5 L 18.4 4.5 A 2.6 2.6 0 0 1 21 7.1 L 21 16.9 A 2.6 2.6 0 0 1 18.4 19.5 L 5.6 19.5 A 2.6 2.6 0 0 1 3 16.9 L 3 7.1 A 2.6 2.6 0 0 1 5.6 4.5 Z M 3 9.5 L 21 9.5 M 3 14.5 L 21 14.5 M 9 4.5 L 9 19.5 M 15 4.5 L 15 19.5"}
    if(id==115u32){return "M 5.6 4 L 18.4 4 A 2.6 2.6 0 0 1 21 6.6 L 21 17.4 A 2.6 2.6 0 0 1 18.4 20 L 5.6 20 A 2.6 2.6 0 0 1 3 17.4 L 3 6.6 A 2.6 2.6 0 0 1 5.6 4 Z M 6.9 9.3 A 1.5 1.5 0 1 0 9.9 9.3 A 1.5 1.5 0 1 0 6.9 9.3 Z M 4 17.5 L 9 12.5 L 12.6 16.1 L 15.2 13.5 L 20 18.3"}
    if(id==116u32){return "M 4 12 L 20 12 M 8 7 L 16 7 M 8 17 L 16 17"}
    if(id==117u32){return "M 9 14 L 4 9 L 9 4 M 4 9 L 14.5 9 A 5.5 5.5 0 0 1 20 14.5 A 5.5 5.5 0 0 1 14.5 20 L 11 20"}
    if(id==118u32){return "M 15 14 L 20 9 L 15 4 M 20 9 L 9.5 9 A 5.5 5.5 0 0 0 4 14.5 A 5.5 5.5 0 0 0 9.5 20 L 13 20"}
    if(id==119u32){return "M 11 3.5 L 12.6 8.4 L 17.5 10 L 12.6 11.6 L 11 16.5 L 9.4 11.6 L 4.5 10 L 9.4 8.4 L 11 3.5 Z M 18.3 14 L 19.2 16.3 L 21.5 17.2 L 19.2 18.1 L 18.3 20.4 L 17.4 18.1 L 15.1 17.2 L 17.4 16.3 L 18.3 14 Z"}
    if(id==120u32){return "M 9.5 18 L 14.5 18 M 10.5 21 L 13.5 21 M 12 3 A 6 6 0 0 0 8.2 13.6 C 8.9 14.2 9.4 15 9.6 15.9 L 14.4 15.9 C 14.6 15 15.1 14.2 15.8 13.6 A 6 6 0 0 0 12 3 Z"}
    if(id==121u32){return "M 5.6 5 L 18.4 5 A 2.6 2.6 0 0 1 21 7.6 L 21 18.4 A 2.6 2.6 0 0 1 18.4 21 L 5.6 21 A 2.6 2.6 0 0 1 3 18.4 L 3 7.6 A 2.6 2.6 0 0 1 5.6 5 Z M 3 10 L 21 10 M 8 3 L 8 7 M 16 3 L 16 7"}
    if(id==122u32){return "M 3 12 A 9 9 0 1 0 21 12 A 9 9 0 1 0 3 12 Z M 12 7 L 12 12.2 L 15.3 14.2"}
    if(id==123u32){return "M 17 3 L 21 7 L 17 11 M 3 11 L 3 9 A 2 2 0 0 1 5 7 L 21 7 M 7 21 L 3 17 L 7 13 M 21 13 L 21 15 A 2 2 0 0 1 19 17 L 3 17"}
    if(id==124u32){return "M 12 4 L 12 15.5 M 7.5 11.5 L 12 16 L 16.5 11.5 M 5 20 L 19 20"}
    if(id==125u32){return "M 11.6 9 L 17.9 9 A 2.6 2.6 0 0 1 20.5 11.6 L 20.5 17.9 A 2.6 2.6 0 0 1 17.9 20.5 L 11.6 20.5 A 2.6 2.6 0 0 1 9 17.9 L 9 11.6 A 2.6 2.6 0 0 1 11.6 9 Z M 5.5 15 L 4.8 15 A 1.8 1.8 0 0 1 3 13.2 L 3 5.8 A 1.8 1.8 0 0 1 4.8 4 L 12.2 4 A 1.8 1.8 0 0 1 14 5.8 L 14 6.5"}
    if(id==126u32){return "M 14 3 L 7 3 A 2 2 0 0 0 5 5 L 5 19 A 2 2 0 0 0 7 21 L 17 21 A 2 2 0 0 0 19 19 L 19 8 L 14 3 Z M 14 3 L 14 8 L 19 8 M 10 12.5 L 8 14.5 L 10 16.5 M 14 12.5 L 16 14.5 L 14 16.5"}
    if(id==127u32){return "M 14 3 L 7 3 A 2 2 0 0 0 5 5 L 5 19 A 2 2 0 0 0 7 21 L 17 21 A 2 2 0 0 0 19 19 L 19 8 L 14 3 Z M 14 3 L 14 8 L 19 8 M 10 12.2 C 9 12.2 8.8 13 8.8 13.8 C 8.8 14.6 8.4 15.1 7.5 15.1 C 8.4 15.1 8.8 15.6 8.8 16.4 C 8.8 17.2 9 18 10 18 M 14 18 C 15 18 15.2 17.2 15.2 16.4 C 15.2 15.6 15.6 15.1 16.5 15.1 C 15.6 15.1 15.2 14.6 15.2 13.8 C 15.2 13 15 12.2 14 12.2"}
    if(id==128u32){return "M 3 12 A 9 9 0 1 0 21 12 A 9 9 0 1 0 3 12 Z M 3 12 L 21 12 M 12 3 C 14.5 5.6 15.8 8.6 15.8 12 C 15.8 15.4 14.5 18.4 12 21 C 9.5 18.4 8.2 15.4 8.2 12 C 8.2 8.6 9.5 5.6 12 3 Z"}
    if(id==129u32){return "M 12 3 A 9 9 0 1 0 12 21 C 13.4 21 14 20.1 14 19.2 C 14 17.7 13 17.5 13 16.3 C 13 15.3 13.8 14.5 15 14.5 L 16.7 14.5 A 4.3 4.3 0 0 0 21 10.2 C 21 6.2 17 3 12 3 Z M 6.5 11.2 A 1.1 1.1 0 1 0 8.7 11.2 A 1.1 1.1 0 1 0 6.5 11.2 Z M 9.1 7.4 A 1.1 1.1 0 1 0 11.3 7.4 A 1.1 1.1 0 1 0 9.1 7.4 Z M 13.3 7.1 A 1.1 1.1 0 1 0 15.5 7.1 A 1.1 1.1 0 1 0 13.3 7.1 Z M 16.3 10.6 A 1.1 1.1 0 1 0 18.5 10.6 A 1.1 1.1 0 1 0 16.3 10.6 Z"}
    if(id==130u32){return "M 4 7 L 4 5 L 20 5 L 20 7 M 9 19 L 15 19 M 12 5 L 12 19"}
    if(id==131u32){return "M 4 7 L 13 7 M 17 7 L 20 7 M 4 17 L 7 17 M 11 17 L 20 17 M 12.8 7 A 2.2 2.2 0 1 0 17.2 7 A 2.2 2.2 0 1 0 12.8 7 Z M 6.8 17 A 2.2 2.2 0 1 0 11.2 17 A 2.2 2.2 0 1 0 6.8 17 Z"}
    if(id==132u32){return "M 9 21 L 6 21 A 2 2 0 0 1 4 19 L 4 5 A 2 2 0 0 1 6 3 L 9 3 M 15 16 L 19 12 L 15 8 M 19 12 L 9 12"}
    if(id==133u32){return "M 12 4 L 3 20 L 21 20 L 12 4 Z M 12 10 L 12 14.5 M 12 17.4 L 12.01 17.4"}
    if(id==134u32){return "M 3 12 A 9 9 0 1 0 21 12 A 9 9 0 1 0 3 12 Z M 12 11 L 12 16 M 12 7.8 L 12.01 7.8"}
    if(id==135u32){return "M 5.1 6 L 18.9 6 A 2.6 2.6 0 0 1 21.5 8.6 L 21.5 15.4 A 2.6 2.6 0 0 1 18.9 18 L 5.1 18 A 2.6 2.6 0 0 1 2.5 15.4 L 2.5 8.6 A 2.6 2.6 0 0 1 5.1 6 Z M 6.5 10 L 6.51 10 M 10 10 L 10.01 10 M 13.5 10 L 13.51 10 M 17 10 L 17.01 10 M 7.5 14 L 16.5 14"}
    if(id==136u32){return "M 3 7 A 2 2 0 0 1 5 5 L 9 5 L 11 7.5 L 19 7.5 A 2 2 0 0 1 21 9.5 L 21 18 A 2 2 0 0 1 19 20 L 5 20 A 2 2 0 0 1 3 18 L 3 7 Z"}
    if(id==137u32){return "M 7 4 L 7 20 M 3.5 16.5 L 7 20 L 10.5 16.5 M 17 20 L 17 4 M 13.5 7.5 L 17 4 L 20.5 7.5"}
    return "M0 0"
}
public func icon_def_for(id : u32) : IconDef {
    var name=icon_name_for(IconId.make(id))
    var title=icon_title_for(IconId.make(id))
    var p=Path{commands:vector<PathCommand>(),fill_rule:0u8}
    var parsed=path_parse(icon_svg(id))
    if(parsed is Result.Ok){var Ok(pp)=parsed else return IconDef{name:name,title:title,viewbox:24.0f,path:p};p=pp}
    return IconDef{name:name,title:title,viewbox:24.0f,path:p}
}
