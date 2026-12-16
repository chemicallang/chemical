// P4.4b date/time/color pickers. Pure ViewBuilder components with controlled
// state. Dates are civil (proleptic Gregorian) values; times are UTC or a fixed
// offset. No timezone database and no DST rules are consulted.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

// ---------------------------------------------------------------------------
// Civil date value (UTC/calendar only; no timezone, no DST).
// ---------------------------------------------------------------------------
public struct UiDate {
    var year : i32
    var month : u8
    var day : u8
    @make func make(year_ : i32, month_ : u8, day_ : u8) : UiDate {
        return UiDate { year : year_, month : month_, day : day_ }
    }
    public func is_set(&self) : bool { return self.year != 0i32 && self.month != 0u8 && self.day != 0u8 }
    public func valid(&self) : bool { return is_valid_date(self.year, self.month, self.day) }
    public func days_in_month(&self) : u8 { return month_days(self.year, self.month) }
    public func weekday(&self) : u8 { return date_weekday(self.year, self.month, self.day) }
    public func compare(&self, other : &UiDate) : i32 { return compare_date(self, other) }
    public func equals_date(&self, other : &UiDate) : bool { return compare_date(self, other) == 0 }
    public func add_days(&self, delta : i32) : UiDate { return date_add_days(self, delta) }
    public func add_months(&self, delta : i32) : UiDate { return date_add_months(self, delta) }
    public func start_of_month(&self) : UiDate { return UiDate.make(self.year, self.month, 1u8) }
    public func iso(&self) : string { return date_iso(self) }
    public func display(&self) : string { return date_display(self) }
}

public func is_leap_year_civil(year : i32) : bool {
    return (year % 4i32 == 0i32 && year % 100i32 != 0i32) || (year % 400i32 == 0i32)
}
public func month_days(year : i32, month : u8) : u8 {
    if(month == 2u8) { if(is_leap_year_civil(year)) { return 29u8 }; return 28u8 }
    if(month == 4u8 || month == 6u8 || month == 9u8 || month == 11u8) { return 30u8 }
    return 31u8
}
public func is_valid_date(year : i32, month : u8, day : u8) : bool {
    if(year < 1i32 || year > 9999i32) { return false }
    if(month < 1u8 || month > 12u8) { return false }
    if(day < 1u8) { return false }
    if(day > month_days(year, month)) { return false }
    return true
}
// 0 = Sunday ... 6 = Saturday (Tomohiko Sakamoto).
public func date_weekday(year : i32, month : u8, day : u8) : u8 {
    var y = year
    if(month < 3u8) { y = y - 1i32 }
    var t : [12]i32 = [0i32, 3i32, 2i32, 5i32, 0i32, 3i32, 5i32, 1i32, 4i32, 6i32, 2i32, 4i32]
    var m = (month as i32) - 1i32
    var w = (y + y / 4i32 - y / 100i32 + y / 400i32 + t[m as size_t] + (day as i32)) % 7i32
    if(w < 0i32) { w = w + 7i32 }
    return w as u8
}
public func compare_date(a : &UiDate, b : &UiDate) : i32 {
    if(a.year != b.year) { if(a.year < b.year) { return -1i32 }; return 1i32 }
    if(a.month != b.month) { if(a.month < b.month) { return -1i32 }; return 1i32 }
    if(a.day != b.day) { if(a.day < b.day) { return -1i32 }; return 1i32 }
    return 0i32
}
public func date_min(a : &UiDate, b : &UiDate) : UiDate {
    if(!a.is_set()) { return *b }
    if(!b.is_set()) { return *a }
    if(compare_date(a, b) <= 0i32) { return *a }
    return *b
}
public func date_max(a : &UiDate, b : &UiDate) : UiDate {
    if(!a.is_set()) { return *b }
    if(!b.is_set()) { return *a }
    if(compare_date(a, b) >= 0i32) { return *a }
    return *b
}
public func date_in_range(d : &UiDate, min_date : &UiDate, max_date : &UiDate) : bool {
    if(min_date.is_set() && compare_date(d, min_date) < 0i32) { return false }
    if(max_date.is_set() && compare_date(d, max_date) > 0i32) { return false }
    return true
}
public func date_add_days(d : &UiDate, delta : i32) : UiDate {
    if(!d.is_set()) { return *d }
    var out = *d
    var n = delta
    if(n >= 0i32) {
        while(n > 0i32) {
            if(out.day < month_days(out.year, out.month)) { out.day = out.day + 1u8 }
            else if(out.month < 12u8) { out.month = out.month + 1u8; out.day = 1u8 }
            else { out.year = out.year + 1i32; out.month = 1u8; out.day = 1u8 }
            n = n - 1i32
        }
    } else {
        while(n < 0i32) {
            if(out.day > 1u8) { out.day = out.day - 1u8 }
            else if(out.month > 1u8) { out.month = out.month - 1u8; out.day = month_days(out.year, out.month) }
            else { out.year = out.year - 1i32; out.month = 12u8; out.day = month_days(out.year, 12u8) }
            n = n + 1i32
        }
    }
    return out
}
public func date_add_months(d : &UiDate, delta : i32) : UiDate {
    if(!d.is_set()) { return *d }
    var total = d.year * 12i32 + (d.month as i32) - 1i32 + delta
    var y = total / 12i32
    var m = total % 12i32
    if(m < 0i32) { m = m + 12i32; y = y - 1i32 }
    var month = (m + 1i32) as u8
    var day = d.day
    var md = month_days(y, month)
    if(day > md) { day = md }
    return UiDate.make(y, month, day)
}
public func date_iso(d : &UiDate) : string {
    var out = string()
    var y = d.year
    if(y < 0i32) { out.append('-'); y = -y }
    if(y < 10i32) { out.append_view("000") }
    else if(y < 100i32) { out.append_view("00") }
    else if(y < 1000i32) { out.append_view("0") }
    out.append_uinteger(y as ubigint)
    out.append('-')
    if(d.month < 10u8) { out.append('0') }
    out.append_uinteger(d.month as ubigint)
    out.append('-')
    if(d.day < 10u8) { out.append('0') }
    out.append_uinteger(d.day as ubigint)
    return out
}
func month_name(month : u8) : string_view {
    var names : [12]string_view = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
    if(month < 1u8 || month > 12u8) { return "" }
    return names[(month - 1u8) as size_t]
}
func weekday_name(dow : u8) : string_view {
    var names : [7]string_view = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"]
    if(dow > 6u8) { return "" }
    return names[dow as size_t]
}
public func date_display(d : &UiDate) : string {
    var out = string()
    var name = month_name(d.month)
    out.append_view(&name)
    out.append(' ')
    out.append_uinteger(d.day as ubigint)
    out.append_view(", ")
    out.append_uinteger(d.year as ubigint)
    return out
}
public func date_month_title(d : &UiDate) : string {
    var out = string()
    var name = month_name(d.month)
    out.append_view(&name)
    out.append(' ')
    out.append_uinteger(d.year as ubigint)
    return out
}
public func date_range_valid(start : &UiDate, end : &UiDate) : bool {
    if(!start.is_set() || !end.is_set()) { return false }
    if(!start.valid() || !end.valid()) { return false }
    return compare_date(start, end) <= 0i32
}
public func date_range_text(start : &UiDate, end : &UiDate) : string {
    var out = string()
    if(!start.is_set()) { out.append_view("Select start date"); return out }
    var a = start.iso()
    out.append_view(&a.to_view())
    if(!end.is_set()) { out.append_view(" → select end date"); return out }
    out.append_view(" → ")
    var b = end.iso()
    out.append_view(&b.to_view())
    return out
}

// ---------------------------------------------------------------------------
// Calendar constants/helpers.
// ---------------------------------------------------------------------------
const CALENDAR_CELLS : u32 = 42u32
public func calendar_cell_date(month : UiDate, index : u32) : UiDate {
    if(!month.is_set()) { return UiDate.make(0i32, 0u8, 0u8) }
    var first = month.start_of_month()
    var offset = (index as i32) - (first.weekday() as i32)
    return first.add_days(offset)
}
public func calendar_cell_in_month(month : UiDate, index : u32) : bool {
    var d = calendar_cell_date(month, index)
    return d.year == month.year && d.month == month.month
}
public func calendar_index_for_date(month : UiDate, date : UiDate) : i32 {
    if(!month.is_set() || !date.is_set()) { return -1i32 }
    if(date.year != month.year || date.month != month.month) { return -1i32 }
    var first = month.start_of_month()
    return (first.weekday() as i32) + (date.day as i32) - 1i32
}
public func calendar_day_key(root_key : Key, index : u32) : Key {
    return key_of("cal_day", (root_key.id() << 8u64) | (index as u64))
}
public func calendar_day_text_key(root_key : Key, index : u32) : Key {
    return key_of("cal_day_text", (root_key.id() << 8u64) | (index as u64))
}
public func calendar_command_for(props : &CalendarProps, index : u32) : CommandId {
    if(!props.command_base.is_valid()) { return CommandId.make(0u32) }
    return CommandId.make(props.command_base.raw() + index)
}
public func calendar_key_date(current : UiDate, code : KeyCode) : UiDate {
    if(!current.is_set()) { return current }
    if(code == KeyCode.Left) { return current.add_days(-1i32) }
    if(code == KeyCode.Right) { return current.add_days(1i32) }
    if(code == KeyCode.Up) { return current.add_days(-7i32) }
    if(code == KeyCode.Down) { return current.add_days(7i32) }
    if(code == KeyCode.Home) { return current.add_days(-(current.weekday() as i32)) }
    if(code == KeyCode.End) { return current.add_days(6i32 - (current.weekday() as i32)) }
    if(code == KeyCode.PageUp) { return current.add_months(-1i32) }
    if(code == KeyCode.PageDown) { return current.add_months(1i32) }
    return current
}
public func calendar_key_date_clamped(current : UiDate, code : KeyCode, min_date : UiDate, max_date : UiDate) : UiDate {
    var d = calendar_key_date(current, code)
    if(!d.is_set()) { return d }
    if(min_date.is_set() && compare_date(&d, &min_date) < 0i32) { return min_date }
    if(max_date.is_set() && compare_date(&d, &max_date) > 0i32) { return max_date }
    return d
}

// P10.1: fixed-height picker rows use the same layout-line/metric lift as the
// kit so labels and month/day cells stay visually centered.
@retained
func pickers_lift_text(b : &mut ViewBuilder, n : NodeId, px : float) {
    if(px > 0.0f && n.is_valid()) { b.transform(n, Transform2D.translate(0.0f, 0.0f - px)) }
}
func pickers_center_text_row(b : &mut ViewBuilder, key : Key, height : float, ts : float, child : NodeId) : NodeId {
    var row = b.row(key, Style.new().width(Dim.Fill()).height(Dim.Px(height * ts)).align_items(Align.Center).justify(Justify.Center))
    b.child(row, child)
    return row
}
@retained
func pickers_button(b : &mut ViewBuilder, key : Key, props : ButtonProps) : NodeId {
    var n = button(b, key, props)
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var lbl_k = key_of("btn_label", key.id())
    switch(ui_internal::view_node_for_key(b, lbl_k)) { Some(t) => { pickers_lift_text(b, t, 10.2f * ts) } None() => {} }
    return n
}
// ---------------------------------------------------------------------------
// Calendar.
// ---------------------------------------------------------------------------
@direct_init public struct CalendarProps {
    var month : UiDate
    var selected : UiDate
    var today : UiDate
    var min_date : UiDate
    var max_date : UiDate
    var command_base : CommandId
    var prev_command : CommandId
    var next_command : CommandId
    var show_outside : bool
    var invalid : bool
    var disabled : bool
    var test_id : string_view
    @make func make(month : UiDate, selected : UiDate, today : UiDate, min_date : UiDate, max_date : UiDate,
                    command_base : CommandId, prev_command : CommandId, next_command : CommandId,
                    show_outside : bool = true, invalid : bool = false, disabled : bool = false, test_id : string_view = "") : CalendarProps {
        return CalendarProps{month:month,selected:selected,today:today,min_date:min_date,max_date:max_date,command_base:command_base,prev_command:prev_command,next_command:next_command,show_outside:show_outside,invalid:invalid,disabled:disabled,test_id:test_id}
    }
}

func calendar_text_style(ts : float, tone : ColorToken) : Style {
    return Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(tone).text_align(TextAlign.Center)
}
func calendar_nav_cell(b : &mut ViewBuilder, key : Key, label : string_view, text : string_view, command : CommandId, disabled : bool, ts : float) : NodeId {
    var n = b.row(key, Style.new().width(Dim.Px(34.0f * ts)).height(Dim.Px(32.0f * ts)).align_items(Align.Center).justify(Justify.Center).background(ColorToken.Secondary).radius(Radius.SM))
    var t = b.text(key_of("nav_text", key.id()), text, Style.new().height(Dim.Px(22.0f * ts)).text(TextRole.Label).foreground(ColorToken.OnSecondary))
    pickers_lift_text(b, t, 8.8f * ts)
    b.child(n, t)
    if(!disabled) { b.focusable(n, 0i32) } else { b.disabled(n, true) }
    if(command.is_valid() && !disabled) { b.command(n, command) }
    b.semantics(n, control_sem(Role.Button, label, disabled, false, false))
    return n
}
func calendar_day_cell(b : &mut ViewBuilder, key : Key, index : u32, d : UiDate, in_month : bool,
                       selected : bool, range_start : bool, range_end : bool, in_range : bool,
                       is_today : bool, enabled : bool, command : CommandId, ts : float, range_mode : bool) : NodeId {
    var bg = ColorToken.Transparent
    var fg = ColorToken.OnSurface
    if(!in_month) { fg = ColorToken.OnSurfaceMuted }
    if(!enabled) { fg = ColorToken.OnSurfaceMuted }
    if(in_range) { bg = ColorToken.Selection }
    if(range_start || range_end || selected) { bg = ColorToken.Primary; fg = ColorToken.OnPrimary }
    var border = Border{width:0.0f,color:ColorToken.Transparent}
    if(is_today) { border = Border{width:1.0f,color:ColorToken.Primary} }
    var n = b.row(key, Style.new().height(Dim.Px(32.0f * ts)).width(Dim.Fill()).align_items(Align.Center).justify(Justify.Center).background(bg).foreground(fg).border(border).radius(Radius.SM))
    var label = string()
    label.append_uinteger(d.day as ubigint)
    var t = b.text(key_of("cal_day_text", key.id()), label.to_view(), Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(fg).text_align(TextAlign.Center))
    pickers_lift_text(b, t, 7.8f * ts)
    b.child(n, t)
    if(enabled) { b.focusable(n, 0i32) } else { b.disabled(n, true) }
    if(command.is_valid() && enabled) { b.command(n, command) }
    var disp = d.display()
    var isos = d.iso()
    var sem = control_sem(Role.Button, disp.to_view(), !enabled, false, selected || range_start || range_end)
    sem.value = isos.to_view()
    sem.pos_in_set = index + 1u32
    sem.set_size = CALENDAR_CELLS
    if(is_today) { sem.description = "Today" }
    if(in_range && !(range_start || range_end)) { sem.states.selected = true }
    b.semantics(n, sem)
    return n
}

func calendar_grid(b : &mut ViewBuilder, key : Key, props : &CalendarProps,
                   range_start : UiDate, range_end : UiDate, range_mode : bool) : NodeId {
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var grid_key = key_of("cal_grid", key.id())
    var cols = vector<GridTrack>()
    var c : u32 = 0u32
    while(c < 7u32) { cols.push(GridTrack.Fr(1.0f)); c = c + 1u32 }
    var rows = vector<GridTrack>()
    var r : u32 = 0u32
    while(r < 7u32) { rows.push(GridTrack.Auto()); r = r + 1u32 }
    var grid = b.grid(grid_key, Style.new().width(Dim.Fill()).height(Dim.Px(226.0f * ts)).gap(Space.XXS), GridTracks{columns:cols.as_span(),rows:rows.as_span(),gap:Space.XXS})
    var wi : u32 = 0u32
    while(wi < 7u32) {
        var wk = key_of("cal_wd", (key.id() << 8u64) | (wi as u64))
        var cell = b.row(wk, Style.new().height(Dim.Px(22.0f * ts)).width(Dim.Fill()).align_items(Align.Center).justify(Justify.Center))
        var wn = weekday_name(wi as u8)
        var wt = b.text(key_of("cal_wd_text", wk.id()), wn, calendar_text_style(ts, ColorToken.OnSurfaceMuted))
        pickers_lift_text(b, wt, 7.8f * ts)
        b.child(cell, wt)
        b.grid_cell(cell, wi as u16, 0u16, 1u16, 1u16)
        b.semantics(cell, kit_sem(Role.Label, wn))
        b.child(grid, cell)
        wi = wi + 1u32
    }
    var i : u32 = 0u32
    while(i < CALENDAR_CELLS) {
        var d = calendar_cell_date(props.month, i)
        var in_month = calendar_cell_in_month(props.month, i)
        var enabled = !props.disabled && d.valid() && date_in_range(&d, &props.min_date, &props.max_date)
        if(!props.show_outside && !in_month) { enabled = false }
        var selected = props.selected.is_set() && d.equals_date(&props.selected) && in_month
        var rs = range_mode && range_start.is_set() && d.equals_date(&range_start)
        var re = range_mode && range_end.is_set() && d.equals_date(&range_end)
        var in_range = false
        if(range_mode && range_start.is_set() && range_end.is_set() && d.valid()) {
            in_range = compare_date(&d, &range_start) >= 0i32 && compare_date(&d, &range_end) <= 0i32
        }
        var is_today = props.today.is_set() && d.equals_date(&props.today)
        var ck = calendar_day_key(key, i)
        var cmd = calendar_command_for(props, i)
        var cell = calendar_day_cell(b, ck, i, d, in_month, selected, rs, re, in_range, is_today, enabled, cmd, ts, range_mode)
        b.grid_cell(cell, (i % 7u32) as u16, (1u32 + i / 7u32) as u16, 1u16, 1u16)
        b.child(grid, cell)
        i = i + 1u32
    }
    return grid
}

public func calendar(b : &mut ViewBuilder, key : Key, props : CalendarProps) : NodeId {
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var root = b.column(key, Style.new().width(Dim.Fill()).padding_all(Space.SM).gap(Space.XS).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.MD))
    var header = b.row(key_of("cal_header", key.id()), Style.new().width(Dim.Fill()).height(Dim.Px(34.0f * ts)).gap(Space.XS).align_items(Align.Center).justify(Justify.SpaceBetween))
    var prev = calendar_nav_cell(b, key_of("cal_prev", (key.id() << 8u64) | 1u64), "Previous month", "<", props.prev_command, props.disabled, ts)
    b.child(header, prev)
    var month_title = date_month_title(&props.month)
    var title = b.text(key_of("cal_title", key.id()), month_title.to_view(), Style.new().height(Dim.Px(26.0f * ts)).text(TextRole.Label).foreground(ColorToken.OnSurface))
    pickers_lift_text(b, title, 6.8f * ts)
    var title_row = pickers_center_text_row(b, key_of("cal_title_row", key.id()), 34.0f, ts, title)
    b.child(header, title_row)
    var next = calendar_nav_cell(b, key_of("cal_next", (key.id() << 8u64) | 2u64), "Next month", ">", props.next_command, props.disabled, ts)
    b.child(header, next)
    b.child(root, header)
    var bad = props.invalid || !props.month.valid()
    if(bad) {
        var err = b.text(key_of("cal_error", key.id()), "Invalid calendar month", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.Danger));pickers_lift_text(b, err, 7.8f * ts)
        b.child(root, err)
    } else {
        var grid = calendar_grid(b, key, &props, UiDate.make(0i32, 0u8, 0u8), UiDate.make(0i32, 0u8, 0u8), false)
        b.child(root, grid)
    }
    var sem = kit_sem(Role.Group, "Calendar")
    sem.description = month_title.to_view()
    sem.states.invalid = bad
    sem.states.disabled = props.disabled
    b.semantics(root, sem)
    if(props.test_id.size() > 0u) { b.test_id(root, props.test_id) }
    return root
}

// ---------------------------------------------------------------------------
// DatePicker: field + anchored calendar popover.
// ---------------------------------------------------------------------------
@direct_init public struct DatePickerProps {
    var label : string_view
    var value : UiDate
    var month : UiDate
    var open : bool
    var min_date : UiDate
    var max_date : UiDate
    var command_base : CommandId
    var prev_command : CommandId
    var next_command : CommandId
    var open_command : CommandId
    var close_command : CommandId
    var show_outside : bool
    var invalid : bool
    var disabled : bool
    var test_id : string_view
    @make func make(label : string_view, value : UiDate, month : UiDate, open : bool, min_date : UiDate, max_date : UiDate,
                    command_base : CommandId, prev_command : CommandId, next_command : CommandId,
                    open_command : CommandId, close_command : CommandId,
                    show_outside : bool = true, invalid : bool = false, disabled : bool = false, test_id : string_view = "") : DatePickerProps {
        return DatePickerProps{label:label,value:value,month:month,open:open,min_date:min_date,max_date:max_date,command_base:command_base,prev_command:prev_command,next_command:next_command,open_command:open_command,close_command:close_command,show_outside:show_outside,invalid:invalid,disabled:disabled,test_id:test_id}
    }
}
func picker_label(b : &mut ViewBuilder, key : Key, label : string_view, ts : float) : NodeId {
    var n = b.text(key_of("picker_label", key.id()), label, Style.new().height(Dim.Px(24.0f * ts)).text(TextRole.Label).foreground(ColorToken.OnSurface))
    pickers_lift_text(b, n, 8.8f * ts)
    return n
}
func picker_field(b : &mut ViewBuilder, key : Key, value_text : string_view, placeholder : string_view, command : CommandId, invalid : bool, disabled : bool, ts : float) : NodeId {
    var border = ColorToken.Border
    if(invalid) { border = ColorToken.Danger }
    var n = b.row(key, Style.new().width(Dim.Fill()).height(Dim.Px(38.0f * ts)).padding_all(Space.XS).gap(Space.XS).align_items(Align.Center).justify(Justify.SpaceBetween).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:border}).radius(Radius.MD))
    var shown = value_text
    var tone = ColorToken.OnSurface
    if(shown.size() == 0u) { shown = placeholder; tone = ColorToken.OnSurfaceFaint }
    var t = b.text(key_of("picker_value", key.id()), shown, Style.new().height(Dim.Px(22.0f * ts)).width(Dim.Fill()).text(TextRole.Body).foreground(tone).max_lines(1u16).text_overflow(TextOverflow.Ellipsis))
    pickers_lift_text(b, t, 10.5f * ts)
    b.child(n, t)
    if(!disabled) { b.focusable(n, 0i32) } else { b.disabled(n, true) }
    if(command.is_valid() && !disabled) { b.command(n, command) }
    control_states(b, n)
    var sem = control_sem(Role.Button, "Choose date", disabled, false, false)
    sem.value = shown
    sem.states.invalid = invalid
    sem.has_popup = true
    sem.actions.press = true
    b.semantics(n, sem)
    return n
}
public func date_picker(b : &mut ViewBuilder, key : Key, props : DatePickerProps) : NodeId {
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var root = b.column(key, Style.new().width(Dim.Fill()).gap(Space.XS))
    if(props.label.size() > 0u) { b.child(root, picker_label(b, key, props.label, ts)) }
    var shown = string()
    if(props.value.is_set()) { shown = props.value.iso() }
    var value_text = shown.to_view()
    var field = picker_field(b, key_of("dp_field", key.id()), value_text, "Select date", props.open_command, props.invalid, props.disabled, ts)
    b.child(root, field)
    if(props.invalid) {
        var err = b.text(key_of("dp_error", key.id()), "Enter a valid date", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.Danger));pickers_lift_text(b, err, 7.8f * ts)
        b.child(root, err)
    }
    if(props.open && !props.disabled) {
        var pp = PopoverProps.make(field, true, props.close_command, OverlayPlacement.BottomStart, 6.0f, 320.0f * ts, false, "")
        var pop = popover(b, key_of("dp_popover", key.id()), pp)
        if(pop.is_valid()) {
            var cp = CalendarProps.make(props.month, props.value, UiDate.make(0i32,0u8,0u8), props.min_date, props.max_date, props.command_base, props.prev_command, props.next_command, props.show_outside, props.invalid, props.disabled, "")
            var cal = calendar(b, key_of("dp_calendar", key.id()), cp)
            b.child(pop, cal)
            b.child(root, pop)
        }
    }
    return root
}

// ---------------------------------------------------------------------------
// DateRangePicker: start/end range with order validation.
// ---------------------------------------------------------------------------
@direct_init public struct DateRangePickerProps {
    var label : string_view
    var start : UiDate
    var end : UiDate
    var hover : UiDate
    var month : UiDate
    var open : bool
    var min_date : UiDate
    var max_date : UiDate
    var command_base : CommandId
    var prev_command : CommandId
    var next_command : CommandId
    var open_command : CommandId
    var apply_command : CommandId
    var cancel_command : CommandId
    var show_outside : bool
    var invalid : bool
    var disabled : bool
    var test_id : string_view
    @make func make(label : string_view, start : UiDate, end : UiDate, hover : UiDate, month : UiDate, open : bool,
                    min_date : UiDate, max_date : UiDate, command_base : CommandId,
                    prev_command : CommandId, next_command : CommandId,
                    open_command : CommandId, apply_command : CommandId, cancel_command : CommandId,
                    show_outside : bool = true, invalid : bool = false, disabled : bool = false, test_id : string_view = "") : DateRangePickerProps {
        return DateRangePickerProps{label:label,start:start,end:end,hover:hover,month:month,open:open,min_date:min_date,max_date:max_date,command_base:command_base,prev_command:prev_command,next_command:next_command,open_command:open_command,apply_command:apply_command,cancel_command:cancel_command,show_outside:show_outside,invalid:invalid,disabled:disabled,test_id:test_id}
    }
}
public func date_range_picker(b : &mut ViewBuilder, key : Key, props : DateRangePickerProps) : NodeId {
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var order_bad = props.start.is_set() && props.end.is_set() && !date_range_valid(&props.start, &props.end)
    var bad = props.invalid || order_bad
    var root = b.column(key, Style.new().width(Dim.Fill()).padding_all(Space.MD).gap(Space.SM).background(ColorToken.SurfaceRaised).border(Border{width:1.0f,color:ColorToken.Border}).radius(Radius.LG))
    var header = b.row(key_of("dr_header", key.id()), Style.new().width(Dim.Fill()).align_items(Align.Center).justify(Justify.SpaceBetween).gap(Space.SM))
    var title_col = b.column(key_of("dr_title_col", key.id()), Style.new().gap(Space.XXS))
    if(props.label.size() > 0u) { b.child(title_col, picker_label(b, key, props.label, ts)) }
    var range_text = date_range_text(&props.start, &props.end)
    var rt = b.text(key_of("dr_value", key.id()), range_text.to_view(), Style.new().height(Dim.Px(22.0f * ts)).text(TextRole.Body).foreground(ColorToken.OnSurface))
    pickers_lift_text(b, rt, 10.5f * ts)
    b.child(title_col, rt)
    b.child(header, title_col)
    if(!props.open) {
        var openb = pickers_button(b, key_of("dr_open", (key.id() << 8u64) | 1u64), ButtonProps.make("Custom range", props.open_command, ButtonVariant.Secondary, ControlSize.Sm, 0u32, false, props.disabled, ""))
        b.child(header, openb)
    }
    b.child(root, header)
    if(order_bad) {
        var err = b.text(key_of("dr_error", key.id()), "End date must be on or after start date", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.Danger));pickers_lift_text(b, err, 7.8f * ts)
        b.child(root, err)
    }
    if(props.open && !props.disabled) {
        // Month navigation mirrors Calendar so previous/next commands supplied
        // by range-picker callers are reachable from the open range grid.
        var nav = b.row(key_of("dr_nav", key.id()), Style.new().width(Dim.Fill()).height(Dim.Px(34.0f * ts)).gap(Space.XS).align_items(Align.Center).justify(Justify.SpaceBetween))
        var prev = calendar_nav_cell(b, key_of("dr_prev", (key.id() << 8u64) | 4u64), "Previous month", "<", props.prev_command, props.disabled, ts)
        b.child(nav, prev)
        var month_title = date_month_title(&props.month)
        var mt = b.text(key_of("dr_month", key.id()), month_title.to_view(), Style.new().height(Dim.Px(26.0f * ts)).text(TextRole.Label).foreground(ColorToken.OnSurface))
        pickers_lift_text(b, mt, 6.8f * ts)
        var mt_row = pickers_center_text_row(b, key_of("dr_month_row", key.id()), 34.0f, ts, mt)
        b.child(nav, mt_row)
        var next = calendar_nav_cell(b, key_of("dr_next", (key.id() << 8u64) | 5u64), "Next month", ">", props.next_command, props.disabled, ts)
        b.child(nav, next)
        b.child(root, nav)
        var cp = CalendarProps.make(props.month, UiDate.make(0i32, 0u8, 0u8), UiDate.make(0i32, 0u8, 0u8), props.min_date, props.max_date, props.command_base, props.prev_command, props.next_command, props.show_outside, bad, props.disabled, "")
        var range_end = props.end
        if(!range_end.is_set() && props.hover.is_set() && props.start.is_set()) { range_end = props.hover }
        var grid = calendar_grid(b, key_of("dr_cal", key.id()), &cp, props.start, range_end, true)
        b.child(root, grid)
        var actions = b.row(key_of("dr_actions", key.id()), Style.new().width(Dim.Fill()).height(Dim.Px(40.0f * ts)).gap(Space.SM).align_items(Align.Center).justify(Justify.End))
        var cancel = pickers_button(b, key_of("dr_cancel", (key.id() << 8u64) | 2u64), ButtonProps.make("Cancel", props.cancel_command, ButtonVariant.Ghost, ControlSize.Sm, 0u32, false, props.disabled, ""))
        b.child(actions, cancel)
        var apply = pickers_button(b, key_of("dr_apply", (key.id() << 8u64) | 3u64), ButtonProps.make("Apply range", props.apply_command, ButtonVariant.Primary, ControlSize.Sm, 0u32, false, props.disabled || !date_range_valid(&props.start, &props.end), ""))
        b.child(actions, apply)
        b.child(root, actions)
    }
    var sem = kit_sem(Role.Group, props.label)
    sem.description = "Date range"
    sem.value = range_text.to_view()
    sem.states.invalid = bad
    sem.states.disabled = props.disabled
    b.semantics(root, sem)
    if(props.test_id.size() > 0u) { b.test_id(root, props.test_id) }
    return root
}

// ---------------------------------------------------------------------------
// TimePicker: controlled hour/minute with a fixed UTC offset.
// ---------------------------------------------------------------------------
public enum TimeFormat { H12, H24 }
public struct UiTime {
    var hour : u8
    var minute : u8
    @make func make(hour_ : u8, minute_ : u8) : UiTime { return UiTime { hour : hour_, minute : minute_ } }
    public func valid(&self) : bool { return self.hour < 24u8 && self.minute < 60u8 }
    public func minutes_of_day(&self) : u32 { return (self.hour as u32) * 60u32 + (self.minute as u32) }
}
public func time_is_valid(value : &UiTime, minute_step : u8) : bool {
    if(!value.valid()) { return false }
    if(minute_step == 0u8) { return false }
    if(60u8 % minute_step != 0u8) { return false }
    if(value.minute % minute_step != 0u8) { return false }
    return true
}
public func time_offset_text(offset_minutes : i32) : string {
    var out = string()
    var sign = '+'
    var v = offset_minutes
    if(v < 0i32) { sign = '-'; v = -v }
    var h = v / 60i32
    var m = v % 60i32
    out.append_view("UTC")
    out.append(sign)
    if(h < 10i32) { out.append('0') }
    out.append_uinteger(h as ubigint)
    out.append(':')
    if(m < 10i32) { out.append('0') }
    out.append_uinteger(m as ubigint)
    out.append_view(" (fixed offset)")
    return out
}
public func time_format(v : &UiTime, format : TimeFormat) : string {
    var out = string()
    var h = v.hour as i32
    if(format == TimeFormat.H12) {
        var suffix : string_view = " AM"
        if(h >= 12i32) { suffix = " PM" }
        var display = h % 12i32
        if(display == 0i32) { display = 12i32 }
        out.append_uinteger(display as ubigint)
        out.append(':')
        if(v.minute < 10u8) { out.append('0') }
        out.append_uinteger(v.minute as ubigint)
        out.append_view(&suffix)
    } else {
        if(v.hour < 10u8) { out.append('0') }
        out.append_uinteger(v.hour as ubigint)
        out.append(':')
        if(v.minute < 10u8) { out.append('0') }
        out.append_uinteger(v.minute as ubigint)
    }
    return out
}
public func time_minute_at(step : u8, index : u32) : u8 {
    if(step == 0u8) { return 0u8 }
    var m = (index as u32) * (step as u32)
    if(m >= 60u32) { return 0u8 }
    return m as u8
}
public func timepicker_hour_command(props : &TimePickerProps, hour : u8) : CommandId {
    if(!props.command_base.is_valid()) { return CommandId.make(0u32) }
    return CommandId.make(props.command_base.raw() + (hour as u32))
}
public func timepicker_minute_command(props : &TimePickerProps, index : u32) : CommandId {
    if(!props.command_base.is_valid()) { return CommandId.make(0u32) }
    return CommandId.make(props.command_base.raw() + 100u32 + index)
}
@direct_init public struct TimePickerProps {
    var label : string_view
    var value : UiTime
    var format : TimeFormat
    var minute_step : u8
    var offset_minutes : i32
    var open : bool
    var command_base : CommandId
    var open_command : CommandId
    var close_command : CommandId
    var invalid : bool
    var disabled : bool
    var test_id : string_view
    @make func make(label : string_view, value : UiTime, format : TimeFormat, minute_step : u8, offset_minutes : i32,
                    open : bool, command_base : CommandId, open_command : CommandId, close_command : CommandId,
                    invalid : bool = false, disabled : bool = false, test_id : string_view = "") : TimePickerProps {
        return TimePickerProps{label:label,value:value,format:format,minute_step:minute_step,offset_minutes:offset_minutes,open:open,command_base:command_base,open_command:open_command,close_command:close_command,invalid:invalid,disabled:disabled,test_id:test_id}
    }
}
func time_picker_cell(b : &mut ViewBuilder, key : Key, label : string_view, selected : bool, enabled : bool, command : CommandId, ts : float) : NodeId {
    var bg = ColorToken.SurfaceSunken
    var fg = ColorToken.OnSurface
    if(selected) { bg = ColorToken.Primary; fg = ColorToken.OnPrimary }
    var n = b.row(key, Style.new().height(Dim.Px(30.0f * ts)).width(Dim.Fill()).align_items(Align.Center).justify(Justify.Center).background(bg).radius(Radius.SM))
    var t = b.text(key_of("tp_cell_text", key.id()), label, Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(fg).text_align(TextAlign.Center))
    pickers_lift_text(b, t, 7.8f * ts)
    b.child(n, t)
    if(enabled) { b.focusable(n, 0i32) } else { b.disabled(n, true) }
    if(command.is_valid() && enabled) { b.command(n, command) }
    b.semantics(n, control_sem(Role.Button, label, !enabled, false, selected))
    return n
}
public func time_picker(b : &mut ViewBuilder, key : Key, props : TimePickerProps) : NodeId {
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var bad = props.invalid || !time_is_valid(&props.value, props.minute_step) || props.offset_minutes < -1440i32 || props.offset_minutes > 1440i32
    var root = b.column(key, Style.new().width(Dim.Fill()).gap(Space.XS))
    if(props.label.size() > 0u) { b.child(root, picker_label(b, key, props.label, ts)) }
    var value_text = time_format(&props.value, props.format)
    var field = picker_field(b, key_of("tp_field", key.id()), value_text.to_view(), "Select time", props.open_command, bad, props.disabled, ts)
    b.child(root, field)
    var off = time_offset_text(props.offset_minutes)
    var ot = b.text(key_of("tp_offset", key.id()), off.to_view(), Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted))
    pickers_lift_text(b, ot, 7.8f * ts)
    b.child(root, ot)
    if(bad) {
        var err = b.text(key_of("tp_error", key.id()), "Enter a valid time (minute must match the step)", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.Danger));pickers_lift_text(b, err, 7.8f * ts)
        b.child(root, err)
    }
    if(props.open && !props.disabled) {
        var pp = PopoverProps.make(field, true, props.close_command, OverlayPlacement.BottomStart, 6.0f, 330.0f * ts, false, "")
        var pop = popover(b, key_of("tp_popover", key.id()), pp)
        if(pop.is_valid()) {
            var sh = b.text(key_of("tp_hours_label", key.id()), "Hour", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted))
            pickers_lift_text(b, sh, 7.8f * ts)
            b.child(pop, sh)
            var hcols = vector<GridTrack>()
            var hc : u32 = 0u32
            while(hc < 6u32) { hcols.push(GridTrack.Fr(1.0f)); hc = hc + 1u32 }
            var hrows = vector<GridTrack>()
            var hr : u32 = 0u32
            while(hr < 4u32) { hrows.push(GridTrack.Auto()); hr = hr + 1u32 }
            var hg = b.grid(key_of("tp_hours", key.id()), Style.new().width(Dim.Fill()).height(Dim.Px(126.0f * ts)).gap(Space.XXS), GridTracks{columns:hcols.as_span(),rows:hrows.as_span(),gap:Space.XXS})
            var h : u32 = 0u32
            while(h < 24u32) {
                var hk = key_of("tp_hour", (key.id() << 8u64) | (h as u64))
                var label = string()
                if(props.format == TimeFormat.H12) {
                    var display = (h % 12u32)
                    if(display == 0u32) { display = 12u32 }
                    label.append_uinteger(display as ubigint)
                    if(h < 12u32) { label.append_view(" AM") } else { label.append_view(" PM") }
                } else {
                    if(h < 10u32) { label.append('0') }
                    label.append_uinteger(h as ubigint)
                }
                var cell = time_picker_cell(b, hk, label.to_view(), h == (props.value.hour as u32), true, timepicker_hour_command(&props, h as u8), ts)
                b.grid_cell(cell, (h % 6u32) as u16, (h / 6u32) as u16, 1u16, 1u16)
                b.child(hg, cell)
                h = h + 1u32
            }
            b.child(pop, hg)
            var sm = b.text(key_of("tp_minutes_label", key.id()), "Minute", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted))
            pickers_lift_text(b, sm, 7.8f * ts)
            b.child(pop, sm)
            var mcount = 60u32 / (props.minute_step as u32)
            var mcols = vector<GridTrack>()
            var mc : u32 = 0u32
            while(mc < 6u32) { mcols.push(GridTrack.Fr(1.0f)); mc = mc + 1u32 }
            var mrows = vector<GridTrack>()
            var mr : u32 = 0u32
            while(mr < ((mcount + 5u32) / 6u32)) { mrows.push(GridTrack.Auto()); mr = mr + 1u32 }
            var mg = b.grid(key_of("tp_minutes", key.id()), Style.new().width(Dim.Fill()).height(Dim.Px(((mcount + 5u32) / 6u32) as float * 32.0f * ts)).gap(Space.XXS), GridTracks{columns:mcols.as_span(),rows:mrows.as_span(),gap:Space.XXS})
            var mi : u32 = 0u32
            while(mi < mcount) {
                var mk = key_of("tp_minute", (key.id() << 8u64) | (mi as u64))
                var mv = time_minute_at(props.minute_step, mi)
                var label = string()
                if(mv < 10u8) { label.append('0') }
                label.append_uinteger(mv as ubigint)
                var sel = props.value.minute == mv
                var cell = time_picker_cell(b, mk, label.to_view(), sel, true, timepicker_minute_command(&props, mi), ts)
                b.grid_cell(cell, (mi % 6u32) as u16, (mi / 6u32) as u16, 1u16, 1u16)
                b.child(mg, cell)
                mi = mi + 1u32
            }
            b.child(pop, mg)
            b.child(root, pop)
        }
    }
    var sem = kit_sem(Role.Group, props.label)
    sem.value = value_text.to_view()
    sem.states.invalid = bad
    sem.states.disabled = props.disabled
    b.semantics(root, sem)
    if(props.test_id.size() > 0u) { b.test_id(root, props.test_id) }
    return root
}

// ---------------------------------------------------------------------------
// ColorPicker: token swatches plus a controlled custom hex/RGB field.
// ---------------------------------------------------------------------------
public func color_token_name(t : ColorToken) : string_view {
    switch(t) {
        ColorToken.Primary=>{return "Primary"} ColorToken.Secondary=>{return "Secondary"}
        ColorToken.Success=>{return "Success"} ColorToken.Warning=>{return "Warning"}
        ColorToken.Danger=>{return "Danger"} ColorToken.Chart1=>{return "Chart 1"}
        ColorToken.Chart2=>{return "Chart 2"} ColorToken.Chart3=>{return "Chart 3"}
        ColorToken.Chart4=>{return "Chart 4"} ColorToken.Chart5=>{return "Chart 5"}
        ColorToken.Chart6=>{return "Chart 6"} ColorToken.OnSurface=>{return "Text"}
        default=>{return "Token"}
    }
    return "Token"
}
func hex_value(c : char) : i32 {
    if(c >= '0' && c <= '9') { return (c - '0') as i32 }
    if(c >= 'a' && c <= 'f') { return (c - 'a') as i32 + 10i32 }
    if(c >= 'A' && c <= 'F') { return (c - 'A') as i32 + 10i32 }
    return -1i32
}
func color_component(text : string_view, start : size_t, len : size_t, out : &mut u8) : bool {
    if(start + len > text.size()) { return false }
    var v = 0i32
    var i : size_t = 0u
    while(i < len) {
        var b = unsafe(text.data()[start + i]) as u8
        var c = b as char
        var h = hex_value(c)
        if(h < 0i32) { return false }
        v = v * 16i32 + h
        i = i + 1u
    }
    *out = v as u8
    return true
}
public func color_parse_hex(text : string_view) : Option<Color> {
    var s = text.trim()
    if(s.size() == 0u) { return Option.None<Color>() }
    if(unsafe(s.data()[0]) != '#') { return Option.None<Color>() }
    var r : u8 = 0u8
    var g : u8 = 0u8
    var bl : u8 = 0u8
    if(s.size() == 4u) {
        var rr = hex_value(unsafe(s.data()[1]) as char)
        var gg = hex_value(unsafe(s.data()[2]) as char)
        var bb = hex_value(unsafe(s.data()[3]) as char)
        if(rr < 0i32 || gg < 0i32 || bb < 0i32) { return Option.None<Color>() }
        r = ((rr * 17i32) as u8)
        g = ((gg * 17i32) as u8)
        bl = ((bb * 17i32) as u8)
        return Option.Some<Color>(Color.rgba(r, g, bl, 255u8))
    }
    if(s.size() != 7u) { return Option.None<Color>() }
    if(!color_component(s, 1u, 2u, &mut r)) { return Option.None<Color>() }
    if(!color_component(s, 3u, 2u, &mut g)) { return Option.None<Color>() }
    if(!color_component(s, 5u, 2u, &mut bl)) { return Option.None<Color>() }
    return Option.Some<Color>(Color.rgba(r, g, bl, 255u8))
}
func color_parse_u8(text : string_view, out : &mut u8) : bool {
    var s = text.trim()
    if(s.size() == 0u || s.size() > 3u) { return false }
    var v = 0i32
    var i : size_t = 0u
    while(i < s.size()) {
        var b = unsafe(s.data()[i]) as u8
        if(b < 48u8 || b > 57u8) { return false }
        v = v * 10i32 + ((b - 48u8) as i32)
        i = i + 1u
    }
    if(v > 255i32) { return false }
    *out = v as u8
    return true
}
public func color_parse_rgb(text : string_view) : Option<Color> {
    var s = text.trim()
    if(s.size() < 6u) { return Option.None<Color>() }
    if(!s.starts_with(&string_view("rgb("))) { return Option.None<Color>() }
    if(unsafe(s.data()[s.size() - 1u]) != ')') { return Option.None<Color>() }
    var body = s.subview(4u, s.size() - 1u)
    var c1 = body.find(&string_view(","))
    if(c1 is Option.None) { return Option.None<Color>() }
    var Some(p1) = c1 else return Option.None<Color>()
    var rest = body.subview(p1 + 1u, body.size())
    var c2 = rest.find(&string_view(","))
    if(c2 is Option.None) { return Option.None<Color>() }
    var Some(p2) = c2 else return Option.None<Color>()
    var a = body.subview(0u, p1)
    var g = rest.subview(0u, p2)
    var btxt = rest.subview(p2 + 1u, rest.size())
    var r : u8 = 0u8
    var gg : u8 = 0u8
    var bb : u8 = 0u8
    if(!color_parse_u8(a, &mut r)) { return Option.None<Color>() }
    if(!color_parse_u8(g, &mut gg)) { return Option.None<Color>() }
    if(!color_parse_u8(btxt, &mut bb)) { return Option.None<Color>() }
    return Option.Some<Color>(Color.rgba(r, gg, bb, 255u8))
}
public func color_parse(text : string_view) : Option<Color> {
    if(text.trim().starts_with(&string_view("#"))) { return color_parse_hex(text) }
    return color_parse_rgb(text)
}
public func color_is_valid(text : string_view) : bool { return color_parse(text) is Option.Some }
func hex_digit(v : u8) : char {
    if(v < 10u8) { return ('0' + (v as char)) }
    return ('A' + ((v - 10u8) as char))
}
public func color_hex(c : &Color) : string {
    var out = string()
    out.append('#')
    out.append(hex_digit(c.r >> 4u8))
    out.append(hex_digit(c.r & 0x0Fu8))
    out.append(hex_digit(c.g >> 4u8))
    out.append(hex_digit(c.g & 0x0Fu8))
    out.append(hex_digit(c.b >> 4u8))
    out.append(hex_digit(c.b & 0x0Fu8))
    return out
}
public func color_rgb_text(c : &Color) : string {
    var out = string()
    out.append_view("rgb(")
    out.append_uinteger(c.r as ubigint)
    out.append_view(", ")
    out.append_uinteger(c.g as ubigint)
    out.append_view(", ")
    out.append_uinteger(c.b as ubigint)
    out.append(')')
    return out
}
@direct_init public struct ColorPickerProps {
    var label : string_view
    var value : string_view
    var selected_token : i32
    var tokens : &[ColorToken]
    var command_base : CommandId
    var input : TextInputProps
    var invalid : bool
    var disabled : bool
    var test_id : string_view
    @make func make(label : string_view, value : string_view, selected_token : i32, tokens : &[ColorToken], command_base : CommandId,
                    input : TextInputProps, invalid : bool = false, disabled : bool = false, test_id : string_view = "") : ColorPickerProps {
        return ColorPickerProps{label:label,value:value,selected_token:selected_token,tokens:tokens,command_base:command_base,input:input,invalid:invalid,disabled:disabled,test_id:test_id}
    }
}
public func color_token_command(props : &ColorPickerProps, index : u32) : CommandId {
    if(!props.command_base.is_valid()) { return CommandId.make(0u32) }
    return CommandId.make(props.command_base.raw() + index)
}
public func color_picker(b : &mut ViewBuilder, key : Key, props : ColorPickerProps) : NodeId {
    var ts = b.frame_data.text_scale
    if(ts <= 0.0f) { ts = 1.0f }
    var bad = props.invalid || (props.value.size() > 0u && !color_is_valid(props.value))
    var root = b.column(key, Style.new().width(Dim.Fill()).gap(Space.XS))
    if(props.label.size() > 0u) { b.child(root, picker_label(b, key, props.label, ts)) }
    var sw = b.wrap(key_of("cp_swatches", key.id()), Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Center))
    var i : size_t = 0u
    while(i < props.tokens.size()) {
        var t = props.tokens[i]
        var selected = props.selected_token == (i as i32)
        var bw = 0.0f
        var bc = ColorToken.Transparent
        if(selected) { bw = 2.0f; bc = ColorToken.OnSurface }
        var swk = key_of("cp_swatch", (key.id() << 8u64) | (i as u64))
        var n = b.row(swk, Style.new().width(Dim.Px(40.0f * ts)).height(Dim.Px(40.0f * ts)).align_items(Align.Center).justify(Justify.Center).background(t).border(Border{width:bw,color:bc}).radius(Radius.MD))
        if(!props.disabled) { b.focusable(n, 0i32) } else { b.disabled(n, true) }
        var cmd = color_token_command(&props, i as u32)
        if(cmd.is_valid() && !props.disabled) { b.command(n, cmd) }
        var name = color_token_name(t)
        var sem = control_sem(Role.Button, name, props.disabled, false, selected)
        b.semantics(n, sem)
        b.child(sw, n)
        i = i + 1u
    }
    b.child(root, sw)
    var inp = props.input
    inp.invalid = bad
    inp.disabled = props.disabled
    inp.value = props.value
    var field = text_input(b, key_of("cp_input", key.id()), inp)
    b.child(root, field)
    var hint = b.text(key_of("cp_hint", key.id()), "Custom color: #RRGGBB or rgb(r, g, b)", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted))
    pickers_lift_text(b, hint, 7.8f * ts)
    b.child(root, hint)
    if(bad) {
        var err = b.text(key_of("cp_error", key.id()), "Enter a valid hex or rgb color", Style.new().height(Dim.Px(20.0f * ts)).text(TextRole.Caption).foreground(ColorToken.Danger));pickers_lift_text(b, err, 7.8f * ts)
        b.child(root, err)
    }
    var sem = kit_sem(Role.Group, props.label)
    sem.value = props.value
    sem.states.invalid = bad
    sem.states.disabled = props.disabled
    b.semantics(root, sem)
    if(props.test_id.size() > 0u) { b.test_id(root, props.test_id) }
    return root
}
