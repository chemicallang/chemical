// Typed DOM access for client modules (proposal 0008, minimal v1 slice).
//
// `dom` is the checked alternative to `#js` for browser code: `document()`,
// `querySelector`, `createElement`, events, `fetch` (with a request shape),
// `location`/`history`, `localStorage` and `URL`, with ordinary Chemical types.
// The Chemical surface uses the browser's own spelling (`querySelector`,
// `activeElement`, `preventDefault`, …), so JS code and component bodies
// transfer without a mapping table. A typo'd method is a compile error, and the
// JS backend maps each call to the browser API (see `raw` below).
//
// JSON bodies: the `json` library is pure Chemical and compiles to the JS
// backend, so a client module can `import json` and call `json::parse` /
// `json::stringify` on a fetch body itself. `dom` deliberately does not import
// it: an app that does not need JSON does not carry it in the client bundle.
//
// Client modules only. The handles name browser objects, so the server job (native)
// has no implementation for them: import `dom` from a `client` module, never from
// `shared` or `server`. `dom/chemical.mod` declares `option host = "js"`, so a
// native job includes this module for its declarations only and a call into one
// of its wrappers is refused at the caller's site (see
// `LabBuildCompiler::mark_declaration_only_modules`); the raw `chx_dom_*` externs
// are also refused by the shared per-symbol target table (`MIRTargetSupport`).
// The mistake is a translation-time diagnostic, not a link error.
//
//     import dom in `client/chemical.mod`, then:
//
//     var doc = dom.document()
//     var button = doc.querySelector("#count").expect("button")
//     button.addEventListener("click", onClick)
//
//     public func onClick(e : &dom::Event) {
//         e.preventDefault()
//         var label = dom::document().getElementById("count").expect("label")
//         label.setText("1")
//     }
//
// Handles are host-managed: a `Document`/`Element`/`Event` is a small value holding
// an opaque id, copies are free, and there is nothing to free. The runtime keeps the
// browser object alive and never reuses an id, so a stale handle cannot silently
// alias a different element.
public namespace dom {

using std::Option;
using std::string;
using std::string_view;

// ---------------------------------------------------------------------------
// Raw host bindings.
//
// One `@extern @no_mangle` declaration per browser operation. The JS backend maps
// the symbol name to `rt.dom.*`; the C/LLVM backends have no definition for these and
// refuse to emit a call to them (the `chx_dom_` rule in `MIRTargetSupport`), which is
// why client modules own them. A handle is `0` for "no element", so an `Option` is built on the safe side
// instead of crossing the boundary as an aggregate.
// ---------------------------------------------------------------------------
public namespace raw {

    @extern @no_mangle
    func chx_dom_document() : usize

    @extern @no_mangle
    func chx_dom_window() : usize

    @extern @no_mangle
    func chx_dom_navigator() : usize

    @extern @no_mangle
    func chx_dom_body(doc : usize) : usize

    @extern @no_mangle
    func chx_dom_active_element(doc : usize) : usize

    @extern @no_mangle
    func chx_dom_title(doc : usize) : *char

    @extern @no_mangle
    func chx_dom_document_element(doc : usize) : usize

    @extern @no_mangle
    func chx_dom_get_element_by_id(doc : usize, id : string_view) : usize

    @extern @no_mangle
    func chx_dom_query_selector(root : usize, selector : string_view) : usize

    // A `NodeList` is a host handle like an element; `length`/`at` read it. The
    // safe side copies the handles into an owned `std::vector<Element>` because a
    // `[]Element` is an unsized C array (no length, zero-size value) and cannot be
    // a return type.
    @extern @no_mangle
    func chx_dom_query_selector_all(root : usize, selector : string_view) : usize

    @extern @no_mangle
    func chx_dom_node_list_length(list : usize) : int

    @extern @no_mangle
    func chx_dom_node_list_at(list : usize, index : int) : usize

    @extern @no_mangle
    func chx_dom_create_element(doc : usize, tag : string_view) : usize

    // ── Layout, inline style and viewport metrics ───────────────────────────
    // A `DOMRect` is a host object handle; the safe wrapper copies its eight
    // `f64` fields into the Chemical struct. Style operations act on the
    // element's `style` object, so one handle names both.
    @extern @no_mangle
    func chx_dom_get_bounding_client_rect(handle : usize) : usize

    @extern @no_mangle
    func chx_dom_rect_x(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_y(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_width(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_height(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_top(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_right(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_bottom(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_rect_left(rect : usize) : f64

    @extern @no_mangle
    func chx_dom_style_set_property(handle : usize, name : string_view, value : string_view)

    @extern @no_mangle
    func chx_dom_style_get_property_value(handle : usize, name : string_view) : *char

    @extern @no_mangle
    func chx_dom_style_remove_property(handle : usize, name : string_view)

    @extern @no_mangle
    func chx_dom_inner_width(window : usize) : f64

    @extern @no_mangle
    func chx_dom_inner_height(window : usize) : f64

    @extern @no_mangle
    func chx_dom_scroll_x(window : usize) : f64

    @extern @no_mangle
    func chx_dom_scroll_y(window : usize) : f64

    @extern @no_mangle
    func chx_dom_set_text(handle : usize, text : string_view)

    @extern @no_mangle
    func chx_dom_text(handle : usize) : *char

    @extern @no_mangle
    func chx_dom_set_html(handle : usize, html : string_view)

    @extern @no_mangle
    func chx_dom_set_attribute(handle : usize, name : string_view, value : string_view)

    @extern @no_mangle
    func chx_dom_get_attribute(handle : usize, name : string_view) : *char

    @extern @no_mangle
    func chx_dom_has_attribute(handle : usize, name : string_view) : int

    @extern @no_mangle
    func chx_dom_remove_attribute(handle : usize, name : string_view)

    @extern @no_mangle
    func chx_dom_set_value(handle : usize, value : string_view)

    @extern @no_mangle
    func chx_dom_value(handle : usize) : *char

    @extern @no_mangle
    func chx_dom_append_child(parent : usize, child : usize)

    @extern @no_mangle
    func chx_dom_remove(handle : usize)

    @extern @no_mangle
    func chx_dom_focus(handle : usize)

    @extern @no_mangle
    func chx_dom_has_class(handle : usize, name : string_view) : int

    @extern @no_mangle
    func chx_dom_add_class(handle : usize, name : string_view)

    @extern @no_mangle
    func chx_dom_remove_class(handle : usize, name : string_view)

    @extern @no_mangle
    func chx_dom_toggle_class(handle : usize, name : string_view) : int

    @extern @no_mangle
    func chx_dom_parent(handle : usize) : usize

    @extern @no_mangle
    func chx_dom_child_count(handle : usize) : int

    @extern @no_mangle
    func chx_dom_child_at(handle : usize, index : int) : usize

    @extern @no_mangle
    func chx_dom_matches(handle : usize, selector : string_view) : int

    @extern @no_mangle
    func chx_dom_closest(handle : usize, selector : string_view) : usize

    // ── Canvas 2D ───────────────────────────────────────────────────────────
    // A context is a handle like an element: `0` means the element is not a
    // canvas (or a 2D context is unavailable), so the safe side returns an
    // `Option`. Coordinates are `f64` — the CSS pixel space the canvas API uses.
    @extern @no_mangle
    func chx_dom_get_context_2d(handle : usize) : usize

    @extern @no_mangle
    func chx_dom_canvas_fill_rect(ctx : usize, x : f64, y : f64, w : f64, h : f64)

    @extern @no_mangle
    func chx_dom_canvas_clear_rect(ctx : usize, x : f64, y : f64, w : f64, h : f64)

    @extern @no_mangle
    func chx_dom_canvas_begin_path(ctx : usize)

    @extern @no_mangle
    func chx_dom_canvas_move_to(ctx : usize, x : f64, y : f64)

    @extern @no_mangle
    func chx_dom_canvas_line_to(ctx : usize, x : f64, y : f64)

    @extern @no_mangle
    func chx_dom_canvas_arc(ctx : usize, x : f64, y : f64, radius : f64, start : f64, end : f64)

    @extern @no_mangle
    func chx_dom_canvas_close_path(ctx : usize)

    @extern @no_mangle
    func chx_dom_canvas_fill(ctx : usize)

    @extern @no_mangle
    func chx_dom_canvas_stroke(ctx : usize)

    @extern @no_mangle
    func chx_dom_canvas_save(ctx : usize)

    @extern @no_mangle
    func chx_dom_canvas_restore(ctx : usize)

    @extern @no_mangle
    func chx_dom_canvas_set_fill_style(ctx : usize, value : string_view)

    @extern @no_mangle
    func chx_dom_canvas_set_stroke_style(ctx : usize, value : string_view)

    @extern @no_mangle
    func chx_dom_canvas_set_line_width(ctx : usize, width : f64)

    @extern @no_mangle
    func chx_dom_canvas_set_font(ctx : usize, font : string_view)

    @extern @no_mangle
    func chx_dom_canvas_fill_text(ctx : usize, text : string_view, x : f64, y : f64)

    @extern @no_mangle
    func chx_dom_canvas_translate(ctx : usize, x : f64, y : f64)

    @extern @no_mangle
    func chx_dom_canvas_rotate(ctx : usize, radians : f64)

    @extern @no_mangle
    func chx_dom_canvas_scale(ctx : usize, x : f64, y : f64)

    @extern @no_mangle
    func chx_dom_canvas_set_transform(ctx : usize, a : f64, b : f64, c : f64, d : f64, e : f64, f : f64)

    // ── Timers, animation frames and pointer events ─────────────────────────
    @extern @no_mangle
    func chx_dom_set_timeout(callback : () => void, delay_ms : int) : int

    @extern @no_mangle
    func chx_dom_clear_timeout(id : int)

    @extern @no_mangle
    func chx_dom_request_animation_frame(callback : (time_ms : f64) => void) : int

    @extern @no_mangle
    func chx_dom_cancel_animation_frame(id : int)

    @extern @no_mangle
    func chx_dom_event_client_x(event : usize) : f64

    @extern @no_mangle
    func chx_dom_event_client_y(event : usize) : f64

    @extern @no_mangle
    func chx_dom_event_button(event : usize) : int

    @extern @no_mangle
    func chx_dom_event_pointer_id(event : usize) : int

    @extern @no_mangle
    func chx_dom_set_pointer_capture(handle : usize, pointer_id : int)

    @extern @no_mangle
    func chx_dom_release_pointer_capture(handle : usize, pointer_id : int)

    @extern @no_mangle
    func chx_dom_on(handle : usize, event : string_view, handler : (e : &Event) => void)

    @extern @no_mangle
    func chx_dom_off(handle : usize, event : string_view, handler : (e : &Event) => void)

    @extern @no_mangle
    func chx_dom_prevent_default(event : usize)

    @extern @no_mangle
    func chx_dom_stop_propagation(event : usize)

    @extern @no_mangle
    func chx_dom_target(event : usize) : usize

    @extern @no_mangle
    func chx_dom_current_target(event : usize) : usize

    @extern @no_mangle
    func chx_dom_key(event : usize) : *char

    @extern @no_mangle
    func chx_dom_fetch_text(url : string_view, handler : (status : int, body : &string_view) => void)

    @extern @no_mangle
    func chx_dom_fetch_request(url : string_view, method : string_view, body : string_view, content_type : string_view, handler : (status : int, body : &string_view) => void)

    @extern @no_mangle
    func chx_dom_fetch_status(url : string_view) : core::async::FutureHandle<'static, int>

    @extern @no_mangle
    func chx_dom_fetch_request_status(url : string_view, method : string_view, body : string_view, content_type : string_view) : core::async::FutureHandle<'static, int>

    // ── Location and history ────────────────────────────────────────────────
    // `window.location` / `window.history` as host handles. A getter returns a
    // host string (`*char`) like the other root accessors; navigation is a
    // command, so it returns nothing.
    @extern @no_mangle
    func chx_dom_location() : usize

    @extern @no_mangle
    func chx_dom_location_href(loc : usize) : *char

    @extern @no_mangle
    func chx_dom_location_pathname(loc : usize) : *char

    @extern @no_mangle
    func chx_dom_location_search(loc : usize) : *char

    @extern @no_mangle
    func chx_dom_location_hash(loc : usize) : *char

    @extern @no_mangle
    func chx_dom_location_origin(loc : usize) : *char

    @extern @no_mangle
    func chx_dom_location_assign(loc : usize, url : string_view)

    @extern @no_mangle
    func chx_dom_location_replace(loc : usize, url : string_view)

    @extern @no_mangle
    func chx_dom_history() : usize

    @extern @no_mangle
    func chx_dom_history_push_state(history : usize, url : string_view)

    @extern @no_mangle
    func chx_dom_history_replace_state(history : usize, url : string_view)

    @extern @no_mangle
    func chx_dom_history_back(history : usize)

    @extern @no_mangle
    func chx_dom_history_forward(history : usize)

    @extern @no_mangle
    func chx_dom_history_go(history : usize, delta : int)

    @extern @no_mangle
    func chx_dom_history_length(history : usize) : int

    @extern @no_mangle
    func chx_dom_storage_get(key : string_view) : *char

    @extern @no_mangle
    func chx_dom_storage_set(key : string_view, value : string_view)

    @extern @no_mangle
    func chx_dom_storage_remove(key : string_view)

    @extern @no_mangle
    func chx_dom_navigator_clipboard(navigator : usize) : usize

    @extern @no_mangle
    func chx_dom_clipboard_write_text(clipboard : usize, text : string_view)

    @extern @no_mangle
    func chx_dom_url_origin(url : string_view) : *char

    @extern @no_mangle
    func chx_dom_url_pathname(url : string_view) : *char

    @extern @no_mangle
    func chx_dom_url_search_param(url : string_view, name : string_view) : *char

} // namespace raw

// A host string (`*char`) as an owned Chemical string. The host allocates
// every returned C string in the JS runtime's linear heap, so copy it into the
// owned `string` and release the host allocation immediately; the copy is the
// only survivor and the safe API never exposes the raw pointer.
func owned(p : *char) : string {
    var out = string()
    if(p == null) {
        return out
    }
    var view = unsafe(string_view(p))
    out.append_view(&view)
    unsafe { dealloc p }
    return out
}

// Copy a host `NodeList` handle into an owned vector. A `[]Element` cannot carry
// a length (unsized arrays have no size and decay to a pointer), so the checked
// surface returns an owned vector; the handles themselves are cheap values.
func copy_node_list(list : usize) : Option<std::vector<Element>> {
    if(list == 0) {
        return Option.None<std::vector<Element>>()
    }
    var count = unsafe(raw::chx_dom_node_list_length(list))
    var out = std::vector<Element>()
    out.reserve(count as size_t)
    var i : int = 0
    while(i < count) {
        out.push(Element { handle : unsafe(raw::chx_dom_node_list_at(list, i)) })
        i = i + 1
    }
    return Option.Some<std::vector<Element>>(out)
}

// ── Document ────────────────────────────────────────────────────────────────
/// The page's document.
@direct_init
public struct Document {
    internal var handle : usize

    /// The element with `id`, if the document has one.
    public func getElementById(&self, id : string_view) : Option<Element> {
        var h = unsafe(raw::chx_dom_get_element_by_id(handle, id))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// The first element matching a CSS selector.
    public func querySelector(&self, selector : string_view) : Option<Element> {
        var h = unsafe(raw::chx_dom_query_selector(handle, selector))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// Every element matching a CSS selector, in document order. `None` only when
    /// the host cannot produce a list (an empty match is `Some` of an empty vector).
    public func querySelectorAll(&self, selector : string_view) : Option<std::vector<Element>> {
        return copy_node_list(unsafe(raw::chx_dom_query_selector_all(handle, selector)))
    }

    public func createElement(&self, tag : string_view) : Element {
        return Element { handle : unsafe(raw::chx_dom_create_element(handle, tag)) }
    }

    public func body(&self) : Element {
        return Element { handle : unsafe(raw::chx_dom_body(handle)) }
    }

    /// The element that currently has keyboard focus, if any.
    public func activeElement(&self) : Option<Element> {
        var h = unsafe(raw::chx_dom_active_element(handle))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    public func title(&self) : string {
        return owned(unsafe(raw::chx_dom_title(handle)))
    }

    /// The root `<html>` element.
    public func documentElement(&self) : Element {
        return Element { handle : unsafe(raw::chx_dom_document_element(handle)) }
    }

    public func addEventListener(&self, event : string_view, handler : (e : &Event) => void) {
        unsafe { raw::chx_dom_on(handle, event, handler) }
    }

    public func removeEventListener(&self, event : string_view, handler : (e : &Event) => void) {
        unsafe { raw::chx_dom_off(handle, event, handler) }
    }
}

// ── Element ─────────────────────────────────────────────────────────────────
@direct_init
public struct Element {
    internal var handle : usize

    public func setText(&self, text : string_view) {
        unsafe { raw::chx_dom_set_text(handle, text) }
    }

    public func textContent(&self) : string {
        return owned(unsafe(raw::chx_dom_text(handle)))
    }

    /// Trusted markup only: the string is parsed as HTML (never pass user input).
    public func setHTML(&self, html : string_view) {
        unsafe { raw::chx_dom_set_html(handle, html) }
    }

    public func setAttribute(&self, name : string_view, value : string_view) {
        unsafe { raw::chx_dom_set_attribute(handle, name, value) }
    }

    public func getAttribute(&self, name : string_view) : Option<string> {
        var p = unsafe(raw::chx_dom_get_attribute(handle, name))
        if(p == null) {
            return Option.None<string>()
        }
        return Option.Some<string>(owned(p))
    }

    public func hasAttribute(&self, name : string_view) : bool {
        return unsafe(raw::chx_dom_has_attribute(handle, name)) != 0
    }

    public func removeAttribute(&self, name : string_view) {
        unsafe { raw::chx_dom_remove_attribute(handle, name) }
    }

    /// An `<input>`/`<textarea>` value.
    public func setValue(&self, value : string_view) {
        unsafe { raw::chx_dom_set_value(handle, value) }
    }

    public func value(&self) : string {
        return owned(unsafe(raw::chx_dom_value(handle)))
    }

    public func appendChild(&self, child : &Element) {
        unsafe { raw::chx_dom_append_child(handle, child.handle) }
    }

    public func remove(&self) {
        unsafe { raw::chx_dom_remove(handle) }
    }

    public func focus(&self) {
        unsafe { raw::chx_dom_focus(handle) }
    }

    /// Register `handler` for `event` (`"click"`, `"input"`, …). The handler runs in
    /// this module's program; the listener table is owned by the browser.
    public func addEventListener(&self, event : string_view, handler : (e : &Event) => void) {
        unsafe { raw::chx_dom_on(handle, event, handler) }
    }

    public func removeEventListener(&self, event : string_view, handler : (e : &Event) => void) {
        unsafe { raw::chx_dom_off(handle, event, handler) }
    }

    public func querySelector(&self, selector : string_view) : Option<Element> {
        var h = unsafe(raw::chx_dom_query_selector(handle, selector))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// Every descendant matching a CSS selector, in document order.
    public func querySelectorAll(&self, selector : string_view) : Option<std::vector<Element>> {
        return copy_node_list(unsafe(raw::chx_dom_query_selector_all(handle, selector)))
    }

    /// The element's viewport rectangle in CSS pixels. A snapshot, like the
    /// browser API: call it again after a layout change.
    public func getBoundingClientRect(&self) : DOMRect {
        var rect = unsafe(raw::chx_dom_get_bounding_client_rect(handle))
        return DOMRect {
            x : unsafe(raw::chx_dom_rect_x(rect)),
            y : unsafe(raw::chx_dom_rect_y(rect)),
            width : unsafe(raw::chx_dom_rect_width(rect)),
            height : unsafe(raw::chx_dom_rect_height(rect)),
            top : unsafe(raw::chx_dom_rect_top(rect)),
            right : unsafe(raw::chx_dom_rect_right(rect)),
            bottom : unsafe(raw::chx_dom_rect_bottom(rect)),
            left : unsafe(raw::chx_dom_rect_left(rect))
        }
    }

    // ── Classes ─────────────────────────────────────────────────────────────
    // The `class` attribute as a token set, so a class name is never spliced into a
    // string: `toggleClass` is what a `class="…"` read-modify-write would break
    // whenever two pieces of code touch the same element.
    /// The element's class tokens as a `ClassList`, the browser spelling.
    public func classList(&self) : ClassList {
        return ClassList { handle : handle }
    }

    public func hasClass(&self, name : string_view) : bool {
        return unsafe(raw::chx_dom_has_class(handle, name)) != 0
    }

    public func addClass(&self, name : string_view) {
        unsafe { raw::chx_dom_add_class(handle, name) }
    }

    public func removeClass(&self, name : string_view) {
        unsafe { raw::chx_dom_remove_class(handle, name) }
    }

    /// Adds `name` when absent, removes it when present; returns whether it is now set.
    public func toggleClass(&self, name : string_view) : bool {
        return unsafe(raw::chx_dom_toggle_class(handle, name)) != 0
    }

    // ── Inline style ────────────────────────────────────────────────────────
    /// The element's inline `style` object (`setProperty`/`getPropertyValue`).
    public func style(&self) : Style {
        return Style { handle : handle }
    }

    // ── Traversal ───────────────────────────────────────────────────────────
    /// The parent element (`None` for the document element or a detached node).
    public func parent(&self) : Option<Element> {
        var h = unsafe(raw::chx_dom_parent(handle))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// Number of *element* children (text nodes are not counted, matching `children`).
    public func childCount(&self) : int {
        return unsafe(raw::chx_dom_child_count(handle))
    }

    /// The element child at `index`, or `None` when there is none.
    public func childAt(&self, index : int) : Option<Element> {
        var h = unsafe(raw::chx_dom_child_at(handle, index))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// Whether this element matches a CSS selector (the element itself, not its
    /// descendants — `querySelector` is the descendant search).
    public func matches(&self, selector : string_view) : bool {
        return unsafe(raw::chx_dom_matches(handle, selector)) != 0
    }

    /// The nearest ancestor-or-self matching `selector`.
    public func closest(&self, selector : string_view) : Option<Element> {
        var h = unsafe(raw::chx_dom_closest(handle, selector))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// The element's 2D drawing context — `None` when this element is not a
    /// `<canvas>` (or the host has no 2D context for it).
    public func getContext2D(&self) : Option<Canvas2D> {
        var h = unsafe(raw::chx_dom_get_context_2d(handle))
        if(h == 0) {
            return Option.None<Canvas2D>()
        }
        return Option.Some<Canvas2D>(Canvas2D { handle : h })
    }

    /// Capture pointer events for `pointerId` until `releasePointerCapture`
    /// (a drag that keeps receiving moves when the pointer leaves the element).
    public func setPointerCapture(&self, pointer_id : int) {
        unsafe { raw::chx_dom_set_pointer_capture(handle, pointer_id) }
    }

    public func releasePointerCapture(&self, pointer_id : int) {
        unsafe { raw::chx_dom_release_pointer_capture(handle, pointer_id) }
    }
}

// ── DOMRect ─────────────────────────────────────────────────────────────────
/// A viewport rectangle in CSS pixels, matching `DOMRect`'s eight fields.
@direct_init
public struct DOMRect {
    public var x : f64
    public var y : f64
    public var width : f64
    public var height : f64
    public var top : f64
    public var right : f64
    public var bottom : f64
    public var left : f64
}

// ── ClassList ───────────────────────────────────────────────────────────────
/// An element's class tokens. Each operation is the existing host class-token
/// call, so two pieces of code can edit the same `class` attribute safely.
@direct_init
public struct ClassList {
    internal var handle : usize

    public func contains(&self, name : string_view) : bool {
        return unsafe(raw::chx_dom_has_class(handle, name)) != 0
    }

    public func add(&self, name : string_view) {
        unsafe { raw::chx_dom_add_class(handle, name) }
    }

    public func remove(&self, name : string_view) {
        unsafe { raw::chx_dom_remove_class(handle, name) }
    }

    /// Adds `name` when absent, removes it when present; returns whether it is now set.
    public func toggle(&self, name : string_view) : bool {
        return unsafe(raw::chx_dom_toggle_class(handle, name)) != 0
    }
}

// ── Style ───────────────────────────────────────────────────────────────────
/// An element's inline style, as the browser's `CSSStyleDeclaration` subset.
@direct_init
public struct Style {
    internal var handle : usize

    public func setProperty(&self, name : string_view, value : string_view) {
        unsafe { raw::chx_dom_style_set_property(handle, name, value) }
    }

    /// The property's value, or the empty string when it is not set.
    public func getPropertyValue(&self, name : string_view) : string {
        return owned(unsafe(raw::chx_dom_style_get_property_value(handle, name)))
    }

    public func removeProperty(&self, name : string_view) {
        unsafe { raw::chx_dom_style_remove_property(handle, name) }
    }
}

// ── Canvas 2D ───────────────────────────────────────────────────────────────
/// A `<canvas>` 2D context, as a host handle.
///
/// The drawing surface an app needs instead of `#js`: paths (`beginPath`,
/// `moveTo`, `lineTo`, `arc`), state (`save`/`restore`, styles, line width),
/// transforms and `fillText`. Coordinates are CSS pixels, matching the browser
/// API, so a wrapper written over `#js` keeps its arithmetic.
@direct_init
public struct Canvas2D {
    internal var handle : usize

    public func fillRect(&self, x : f64, y : f64, w : f64, h : f64) {
        unsafe { raw::chx_dom_canvas_fill_rect(handle, x, y, w, h) }
    }

    public func clearRect(&self, x : f64, y : f64, w : f64, h : f64) {
        unsafe { raw::chx_dom_canvas_clear_rect(handle, x, y, w, h) }
    }

    public func beginPath(&self) {
        unsafe { raw::chx_dom_canvas_begin_path(handle) }
    }

    public func moveTo(&self, x : f64, y : f64) {
        unsafe { raw::chx_dom_canvas_move_to(handle, x, y) }
    }

    public func lineTo(&self, x : f64, y : f64) {
        unsafe { raw::chx_dom_canvas_line_to(handle, x, y) }
    }

    public func arc(&self, x : f64, y : f64, radius : f64, start : f64, end : f64) {
        unsafe { raw::chx_dom_canvas_arc(handle, x, y, radius, start, end) }
    }

    public func closePath(&self) {
        unsafe { raw::chx_dom_canvas_close_path(handle) }
    }

    public func fill(&self) {
        unsafe { raw::chx_dom_canvas_fill(handle) }
    }

    public func stroke(&self) {
        unsafe { raw::chx_dom_canvas_stroke(handle) }
    }

    /// Push/pop the whole context state (style, transform, line width).
    public func save(&self) {
        unsafe { raw::chx_dom_canvas_save(handle) }
    }

    public func restore(&self) {
        unsafe { raw::chx_dom_canvas_restore(handle) }
    }

    /// A CSS color (`"#0af"`, `"rgb(0, 170, 255)"`).
    public func setFillStyle(&self, value : string_view) {
        unsafe { raw::chx_dom_canvas_set_fill_style(handle, value) }
    }

    public func setStrokeStyle(&self, value : string_view) {
        unsafe { raw::chx_dom_canvas_set_stroke_style(handle, value) }
    }

    public func setLineWidth(&self, width : f64) {
        unsafe { raw::chx_dom_canvas_set_line_width(handle, width) }
    }

    /// A CSS font shorthand (`"16px sans-serif"`); used by `fillText`.
    public func setFont(&self, font : string_view) {
        unsafe { raw::chx_dom_canvas_set_font(handle, font) }
    }

    public func fillText(&self, text : string_view, x : f64, y : f64) {
        unsafe { raw::chx_dom_canvas_fill_text(handle, text, x, y) }
    }

    public func translate(&self, x : f64, y : f64) {
        unsafe { raw::chx_dom_canvas_translate(handle, x, y) }
    }

    public func rotate(&self, radians : f64) {
        unsafe { raw::chx_dom_canvas_rotate(handle, radians) }
    }

    public func scale(&self, x : f64, y : f64) {
        unsafe { raw::chx_dom_canvas_scale(handle, x, y) }
    }

    /// Replace the transform with `[a b c d e f]` (the canvas matrix order).
    public func setTransform(&self, a : f64, b : f64, c : f64, d : f64, e : f64, f : f64) {
        unsafe { raw::chx_dom_canvas_set_transform(handle, a, b, c, d, e, f) }
    }
}

// ── Event ───────────────────────────────────────────────────────────────────
@direct_init
public struct Event {
    internal var handle : usize

    public func preventDefault(&self) {
        unsafe { raw::chx_dom_prevent_default(handle) }
    }

    public func stopPropagation(&self) {
        unsafe { raw::chx_dom_stop_propagation(handle) }
    }

    /// The element the event started on.
    public func target(&self) : Option<Element> {
        var h = unsafe(raw::chx_dom_target(handle))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// The element whose listener is running (the attachment point).
    public func currentTarget(&self) : Option<Element> {
        var h = unsafe(raw::chx_dom_current_target(handle))
        if(h == 0) {
            return Option.None<Element>()
        }
        return Option.Some<Element>(Element { handle : h })
    }

    /// The key of a keyboard event (empty for other events).
    public func key(&self) : string {
        return owned(unsafe(raw::chx_dom_key(handle)))
    }

    /// Pointer position in CSS pixels, relative to the viewport.
    public func clientX(&self) : f64 {
        return unsafe(raw::chx_dom_event_client_x(handle))
    }

    public func clientY(&self) : f64 {
        return unsafe(raw::chx_dom_event_client_y(handle))
    }

    /// The mouse button (`0` primary, `1` middle, `2` secondary; `-1` for no button).
    public func button(&self) : int {
        return unsafe(raw::chx_dom_event_button(handle))
    }

    /// The pointer that produced the event (`-1` for a non-pointer event).
    public func pointerId(&self) : int {
        return unsafe(raw::chx_dom_event_pointer_id(handle))
    }
}

// ── Window ──────────────────────────────────────────────────────────────────
/// The browser window: timers, animation frames and window-level events.
@direct_init
public struct Window {
    internal var handle : usize

    /// Run `callback` after `delay_ms`. Returns an id for `clearTimeout`.
    public func setTimeout(&self, callback : () => void, delay_ms : int) : int {
        return unsafe(raw::chx_dom_set_timeout(callback, delay_ms))
    }

    public func clearTimeout(&self, id : int) {
        unsafe { raw::chx_dom_clear_timeout(id) }
    }

    /// Run `callback` before the next paint, with the frame's timestamp in
    /// milliseconds. Returns a cancellation id for `cancelAnimationFrame`.
    public func requestAnimationFrame(&self, callback : (time_ms : f64) => void) : int {
        return unsafe(raw::chx_dom_request_animation_frame(callback))
    }

    public func cancelAnimationFrame(&self, id : int) {
        unsafe { raw::chx_dom_cancel_animation_frame(id) }
    }

    /// The viewport width/height in CSS pixels.
    public func innerWidth(&self) : f64 {
        return unsafe(raw::chx_dom_inner_width(handle))
    }

    public func innerHeight(&self) : f64 {
        return unsafe(raw::chx_dom_inner_height(handle))
    }

    /// The document's horizontal/vertical scroll offset in CSS pixels.
    public func scrollX(&self) : f64 {
        return unsafe(raw::chx_dom_scroll_x(handle))
    }

    public func scrollY(&self) : f64 {
        return unsafe(raw::chx_dom_scroll_y(handle))
    }

    public func addEventListener(&self, event : string_view, handler : (e : &Event) => void) {
        unsafe { raw::chx_dom_on(handle, event, handler) }
    }

    public func removeEventListener(&self, event : string_view, handler : (e : &Event) => void) {
        unsafe { raw::chx_dom_off(handle, event, handler) }
    }
}

// ── Location / History ─────────────────────────────────────────────────────
/// `window.location`: the current URL and navigation commands.
@direct_init
public struct Location {
    internal var handle : usize

    public func href(&self) : string {
        return owned(unsafe(raw::chx_dom_location_href(handle)))
    }

    public func pathname(&self) : string {
        return owned(unsafe(raw::chx_dom_location_pathname(handle)))
    }

    public func search(&self) : string {
        return owned(unsafe(raw::chx_dom_location_search(handle)))
    }

    public func hash(&self) : string {
        return owned(unsafe(raw::chx_dom_location_hash(handle)))
    }

    public func origin(&self) : string {
        return owned(unsafe(raw::chx_dom_location_origin(handle)))
    }

    /// Navigate to `url`, adding a history entry.
    public func assign(&self, url : string_view) {
        unsafe { raw::chx_dom_location_assign(handle, url) }
    }

    /// Navigate to `url`, replacing the current history entry.
    public func replace(&self, url : string_view) {
        unsafe { raw::chx_dom_location_replace(handle, url) }
    }
}

/// `window.history`: session history for an SPA's client-side routes.
@direct_init
public struct History {
    internal var handle : usize

    public func pushState(&self, url : string_view) {
        unsafe { raw::chx_dom_history_push_state(handle, url) }
    }

    public func replaceState(&self, url : string_view) {
        unsafe { raw::chx_dom_history_replace_state(handle, url) }
    }

    public func back(&self) {
        unsafe { raw::chx_dom_history_back(handle) }
    }

    public func forward(&self) {
        unsafe { raw::chx_dom_history_forward(handle) }
    }

    /// Move `delta` entries (`-1` is `back()`, `1` is `forward()`).
    public func go(&self, delta : int) {
        unsafe { raw::chx_dom_history_go(handle, delta) }
    }

    /// Number of entries in the session history.
    public func length(&self) : int {
        return unsafe(raw::chx_dom_history_length(handle))
    }
}

// ── Storage ─────────────────────────────────────────────────────────────────
/// `localStorage`: a string key/value store owned by the browser.
@direct_init
public struct Storage {
    internal var handle : usize

    public func getItem(&self, key : string_view) : Option<string> {
        var p = unsafe(raw::chx_dom_storage_get(key))
        if(p == null) {
            return Option.None<string>()
        }
        return Option.Some<string>(owned(p))
    }

    public func setItem(&self, key : string_view, value : string_view) {
        unsafe { raw::chx_dom_storage_set(key, value) }
    }

    public func removeItem(&self, key : string_view) {
        unsafe { raw::chx_dom_storage_remove(key) }
    }
}

// ── Navigator / Clipboard ───────────────────────────────────────────────────
@direct_init
public struct Navigator {
    internal var handle : usize

    public func clipboard(&self) : Clipboard {
        return Clipboard { handle : unsafe(raw::chx_dom_navigator_clipboard(handle)) }
    }
}

@direct_init
public struct Clipboard {
    internal var handle : usize

    /// Copy `text` to the system clipboard.
    public func writeText(&self, text : string_view) {
        unsafe { raw::chx_dom_clipboard_write_text(handle, text) }
    }
}

// ── Browser roots ───────────────────────────────────────────────────────────
/// The page's document.
public func document() : Document {
    return Document { handle : unsafe(raw::chx_dom_document()) }
}

/// The browser window.
public func window() : Window {
    return Window { handle : unsafe(raw::chx_dom_window()) }
}

/// `localStorage`.
public func localStorage() : Storage {
    return Storage { handle : 0 }
}

/// `navigator`.
public func navigator() : Navigator {
    return Navigator { handle : unsafe(raw::chx_dom_navigator()) }
}

/// `window.location`.
public func location() : Location {
    return Location { handle : unsafe(raw::chx_dom_location()) }
}

/// `window.history`.
public func history() : History {
    return History { handle : unsafe(raw::chx_dom_history()) }
}

// ── fetch ───────────────────────────────────────────────────────────────────
/// `fetch(url)`; `handler` receives the HTTP status (0 when the request failed, and
/// `body` is then the error message) and the response text. The body is borrowed for
/// the duration of the callback — copy it if you need to keep it.
public func fetch(url : string_view, handler : (status : int, body : &string_view) => void) {
    unsafe { raw::chx_dom_fetch_text(url, handler) }
}

/// `fetch(url, { method, headers, body })` with a request shape: `method` is the
/// HTTP verb (`"GET"`, `"POST"`, …; empty means `GET`), `body` the request payload
/// (empty for none) and `content_type` the `Content-Type` header (empty for none).
/// `handler` receives the HTTP status (0 when the request failed, and `body` is
/// then the error message) and the response text. The body is borrowed for the
/// duration of the callback — copy it if you need to keep it.
public func fetchRequest(url : string_view, method : string_view, body : string_view,
                         content_type : string_view,
                         handler : (status : int, body : &string_view) => void) {
    unsafe { raw::chx_dom_fetch_request(url, method, body, content_type, handler) }
}

/// `fetch(url)` in awaitable form: the future resolves to the HTTP status, and `0`
/// means the request failed. Await it inside an `async func`:
///
/// ```
/// async func load(url : string_view) : int {
///     var status = await dom::fetchStatus(url)
///     return status
/// }
/// ```
///
/// A client-only entry point: the native runtimes have no DOM, so this resolves only
/// where the host supplies it (a browser, or the JS backend's harness).
public func fetchStatus(url : string_view) : core::async::FutureHandle<'static, int> {
    return unsafe(raw::chx_dom_fetch_status(url))
}

/// Awaitable form of `fetchRequest`: the future resolves to the HTTP status
/// (`0` on network failure), so `await` suspends on the host request.
public func fetchRequestStatus(url : string_view, method : string_view, body : string_view,
                               content_type : string_view) : core::async::FutureHandle<'static, int> {
    return unsafe(raw::chx_dom_fetch_request_status(url, method, body, content_type))
}

// ── Animation frames ────────────────────────────────────────────────────────
/// Run `callback` before the next paint, with the frame's timestamp in
/// milliseconds. Returns a cancellation id for `cancelAnimationFrame`.
public func requestAnimationFrame(callback : (time_ms : f64) => void) : int {
    return unsafe(raw::chx_dom_request_animation_frame(callback))
}

public func cancelAnimationFrame(id : int) {
    unsafe { raw::chx_dom_cancel_animation_frame(id) }
}

// ── URL ─────────────────────────────────────────────────────────────────────
public func urlOrigin(url : string_view) : string {
    return owned(unsafe(raw::chx_dom_url_origin(url)))
}

public func urlPathname(url : string_view) : string {
    return owned(unsafe(raw::chx_dom_url_pathname(url)))
}

public func urlSearchParam(url : string_view, name : string_view) : Option<string> {
    var p = unsafe(raw::chx_dom_url_search_param(url, name))
    if(p == null) {
        return Option.None<string>()
    }
    return Option.Some<string>(owned(p))
}

} // namespace dom
