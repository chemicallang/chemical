// P4.1 compile-checked equivalents of the catalog examples.
using std::Result;
using std::Unit;

public namespace catalog_snippets {
public func badge_primary(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=badge(b,key("example_badge_primary"),BadgeProps.make("New",BadgeTone.Primary));b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func badge_danger(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=badge(b,key("example_badge_danger"),BadgeProps.make("Error",BadgeTone.Danger,BadgeSize.Sm));b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func divider_horizontal(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=divider(b,key("example_divider_h"),DividerProps.make());b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func divider_vertical(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var n=divider(b,key("example_divider_v"),DividerProps.make(DividerAxis.Vertical));b.child(parent,n);return Result.Ok<NodeId,UiError>(n)
}
public func card_basic(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var c=card(b,key("example_card"),CardProps.make("Account"));var t=b.text(key("example_card_text"),"Ada",Style.new().text(TextRole.Body));b.child(c,t);b.child(parent,c);return Result.Ok<NodeId,UiError>(c)
}
public func card_compact(b : &mut ViewBuilder, parent : NodeId) : Result<NodeId,UiError> {
    var c=card(b,key("example_card_compact"),CardProps.make("",Space.MD,Elevation.Medium));b.child(parent,c);return Result.Ok<NodeId,UiError>(c)
}
public func check() : bool {
    var b=ui_internal::new_view_builder(64u32,320.0f,200.0f);var root=ui_internal::view_root(&b)
    var col=b.column(key("examples"),Style.new().gap(Space.SM));b.child(root,col)
    var _1=badge_primary(&mut b,col);var _2=badge_danger(&mut b,col)
    var _3=divider_horizontal(&mut b,col);var _4=divider_vertical(&mut b,col)
    var _5=card_basic(&mut b,col);var _6=card_compact(&mut b,col)
    return ui_internal::view_diagnostic_count(&b)==0u32
}
}
