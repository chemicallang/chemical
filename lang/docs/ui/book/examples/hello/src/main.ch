// Minimal real Chemical UI app used by the P7.7 getting-started chapter.
// Build/run commands are in this example's README; the app is intentionally
// small so it can be compiled by both TCC and LLVM in the docs check.
using std::Result;
using std::Unit;

@direct_init
public struct HelloApp { }

impl Application for HelloApp {
    public func on_start(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func view(&self, frame : &FrameInfo, b : &mut ViewBuilder) : Result<NodeId, UiError> {
        var root = ui_internal::view_root(b)
        var page_style = Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.XL).gap(Space.MD).background(ColorToken.Surface)
        var page = b.column(key("hello_page"), page_style)
        b.child(root, page)

        var title_style = Style.new().height(Dim.Px(44.0f)).text(TextRole.H1).foreground(ColorToken.OnSurface)
        var title = b.text(key("hello_title"), "Hello, Chemical UI", title_style)
        b.child(page, title)

        var body_style = Style.new().width(Dim.Fill()).height(Dim.Px(24.0f)).text(TextRole.Body).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap)
        var body = b.text(key("hello_body"), "This window is rendered by the same headless/GTK path as the example apps.", body_style)
        b.child(page, body)

        var card_style = Style.new().width(Dim.Px(280.0f)).padding_all(Space.LG).gap(Space.SM).background(ColorToken.SurfaceRaised).border(Border{ width : 1.0f, color : ColorToken.Border }).radius(Radius.LG)
        var card = b.column(key("hello_card"), card_style)
        var card_text_style = Style.new().width(Dim.Fill()).text(TextRole.Label).foreground(ColorToken.OnSurface)
        var card_text = b.text(key("hello_card_text"), "Edit src/main.ch and rebuild.", card_text_style)
        b.child(card, card_text)
        b.child(page, card)
        return Result.Ok<NodeId, UiError>(root)
    }

    public func update(&mut self, ev : &UiEvent, ctx : &mut UiCtx) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func paint(&self, frame : &FrameInfo, canvas : CanvasPaint, p : &mut Painter) : Result<Unit, UiError> {
        return Result.Ok<Unit, UiError>(Unit{})
    }

    public func on_close(&mut self, frame : &FrameInfo, ctx : &mut UiCtx) : CloseAction {
        return CloseAction.Allow
    }
}

public func main(argc : int, argv : **char) : int {
    var app = HelloApp{}
    return run(&mut app, argc, argv)
}
