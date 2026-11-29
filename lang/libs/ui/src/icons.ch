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
    return out
}
func icon_titles() : vector<string_view> {
    var out=vector<string_view>()
    out.push("Settings");out.push("Search");out.push("Home");out.push("Chevron down");out.push("Chevron right");out.push("Check");out.push("Close");out.push("Menu");out.push("User");out.push("Bell");out.push("Add");out.push("More");out.push("Star");out.push("Calendar");out.push("Chart");out.push("Message");out.push("Play");out.push("Pause");out.push("Volume");out.push("Folder");out.push("File");out.push("Download");out.push("Upload");out.push("Trash")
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
