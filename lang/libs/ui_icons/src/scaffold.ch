public func __ui_scaffold_icons() : u32 {
    return 1u
}

using std::Option;
using std::string_view;
using std::vector;

public namespace ui_icons {
public func find(name : string_view) : Option<IconId> {
    if(name.equals_with_len("gear",4u)){return icon_find("settings")}
    if(name.equals_with_len("close",5u)){return icon_find("x")}
    if(name.equals_with_len("add",3u)){return icon_find("plus")}
    if(name.equals_with_len("delete",6u)){return icon_find("trash")}
    return icon_find(name)
}
public func list() : vector<string_view> { return icon_list() }
public func name(id : IconId) : string_view { return icon_name_for(id) }
public func viewbox(id : IconId) : float { return 24.0f }
public func title(id : IconId) : string_view { return icon_title_for(id) }
}
