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
