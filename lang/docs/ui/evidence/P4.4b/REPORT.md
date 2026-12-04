# P4.4b — Date/time/color pickers

**Status:** implementation complete, verification green, awaiting parent review (no commit made).
**Branch:** `feature/ui-linux-completion`
**Evidence:** `lang/docs/ui/evidence/P4.4b/`

## 1. Scope delivered

New `ui_kit/src/pickers.ch` adds five controlled, pure `ViewBuilder` components.
No component owns hidden state or mutates focus; apps own value/month/open/range
state and receive command IDs.

- **Calendar** — six-week month grid with weekday headers, selected/today,
  outside-month cells, `min_date`/`max_date`, invalid month, disabled state and
  command-backed day cells. Keys expose a host-owned keyboard model through
  `calendar_key_date` / `calendar_key_date_clamped` (arrows, Home/End,
  PageUp/PageDown).
- **DatePicker** — controlled ISO date field plus anchored popover Calendar,
  open/close commands, min/max, invalid/disabled and selected value.
- **DateRangePicker** — start/end/hover range panel, order validation
  (`start <= end`), in-range and hover-preview highlight, open/apply/cancel
  commands, and deterministic `date_range_text`.
- **TimePicker** — controlled hour/minute, 12/24-hour display, minute step,
  UTC/fixed offset label and validation. Hour cells are real 0–23 commands;
  minute cells are `command_base + 100 + index` so every `step` value is
  addressable without a hidden list.
- **ColorPicker** — token swatches with selected state plus a controlled custom
  field accepting `#RGB`, `#RRGGBB` and `rgb(r, g, b)`; invalid custom text
  publishes invalid semantics and an inline error.

Date/time values are explicit:

- `UiDate` is a civil proleptic-Gregorian date (`year 1..9999`, month 1..12,
  day 1..31) with no timezone attached.
- `UiTime` is an hour/minute pair. TimePicker only labels UTC or a fixed offset;
  it never consults a timezone database, local zone or DST rules.

The only shared UI change outside the new file is the internal
`ui_internal::view_node_for_key` helper used by tests to inspect keyed nodes
without walking child indices. It is additive and does not affect rendering.

## 2. Public API

```chemical
public struct UiDate { var year : i32; var month : u8; var day : u8
    @make func make(year_ : i32, month_ : u8, day_ : u8) : UiDate
    public func is_set/valid/days_in_month/weekday/compare/equals_date
    public func add_days/add_months/start_of_month/iso/display
}
public func is_leap_year_civil / month_days / is_valid_date / date_weekday
public func compare_date / date_min / date_max / date_in_range
public func date_add_days / date_add_months / date_iso / date_display
public func date_month_title / date_range_valid / date_range_text

public func calendar_cell_date / calendar_cell_in_month
public func calendar_index_for_date / calendar_day_key / calendar_day_text_key
public func calendar_command_for / calendar_key_date / calendar_key_date_clamped

public struct CalendarProps {
    var month, selected, today, min_date, max_date : UiDate
    var command_base, prev_command, next_command : CommandId
    var show_outside, invalid, disabled : bool
    var test_id : string_view
    @make func make(...)
}
public func calendar(b, key, props) : NodeId

public struct DatePickerProps {
    var label : string_view; var value, month : UiDate; var open : bool
    var min_date, max_date : UiDate
    var command_base, prev_command, next_command, open_command, close_command : CommandId
    var show_outside, invalid, disabled : bool; var test_id : string_view
    @make func make(...)
}
public func date_picker(b, key, props) : NodeId

public struct DateRangePickerProps {
    var label : string_view; var start, end, hover, month : UiDate; var open : bool
    var min_date, max_date : UiDate
    var command_base, prev_command, next_command : CommandId
    var open_command, apply_command, cancel_command : CommandId
    var show_outside, invalid, disabled : bool; var test_id : string_view
    @make func make(...)
}
public func date_range_picker(b, key, props) : NodeId

public enum TimeFormat { H12, H24 }
public struct UiTime { var hour : u8; var minute : u8
    @make func make(hour_ : u8, minute_ : u8) : UiTime
    public func valid/minutes_of_day
}
public func time_is_valid / time_offset_text / time_format / time_minute_at
public func timepicker_hour_command / timepicker_minute_command
public struct TimePickerProps { ... }
public func time_picker(b, key, props) : NodeId

public struct ColorPickerProps {
    var label : string_view; var value : string_view; var selected_token : i32
    var tokens : &[ColorToken]; var command_base : CommandId
    var input : TextInputProps; var invalid, disabled : bool; var test_id : string_view
    @make func make(...)
}
public func color_token_name / color_parse_hex / color_parse_rgb / color_parse
public func color_is_valid / color_hex / color_rgb_text / color_token_command
public func color_picker(b, key, props) : NodeId
```

Day cells publish `command_base + cell_index`; apps decode with
`calendar_cell_date(month, index)`. Time hour cells publish
`command_base + hour`; minute cells publish `command_base + 100 + index`
(decode with `time_minute_at(step, index)`). Token swatches publish
`command_base + token_index`.

## 3. Dashboard integration

`lang/examples/ui_dashboard/src/dashboard.ch` now has a visible **Custom range**
button in the filter area. It opens a real `DateRangePicker` panel wired to:

- `CMD_RANGE_CUSTOM` (open/select custom),
- `CMD_CUSTOM_PREV` / `CMD_CUSTOM_NEXT` (month navigation),
- `CMD_CUSTOM_DAY + 0..41` (day selection),
- `CMD_CUSTOM_APPLY` / `CMD_CUSTOM_CANCEL`.

Applying a valid range closes the panel and writes the selected dates into the
status line; cancelling leaves the previous `24h`/`7d`/`30d` command state
untouched. The existing range commands remain `CMD_RANGE + 0..2`, and chart/KPI
behavior for those ranges is unchanged. Segment labels were widened from
`7d`/`30d` to `7 days`/`30 days` to keep every segment above the audit's 24 px
minimum target; the command mapping and range behavior are unchanged.

Dashboard audits include the custom panel open at 1440×900 and 640×1000 and
report 0 errors. `overview_custom_range.png` was added to the dashboard tour.

Settings was intentionally left unchanged. Its appearance accent area already
has token swatches and a working accent command; adding ColorPicker there would
not improve the real app, so ColorPicker is exercised in the component gallery
(token-selected and custom `#1D4ED8` states) instead.

## 4. Tests and exact results

`lang/tests/ui/src/pickers.ch` covers:

- civil date math (leap years, month lengths, weekday, add days/months clamp,
  range order, grid cell dates/outside-month flags);
- Calendar builder, selected/today/outside-month, min/max disabling, invalid
  month and command publication;
- DatePicker field value/popup semantics; DateRangePicker value text, apply
  command, invalid order, error text and disabled Apply;
- TimePicker 12/24 formatting, midnight, step validation, offset labels,
  hour/minute commands and invalid step;
- ColorPicker hex/rgb parsing, hex formatting, token commands, selected state,
  custom invalid state and error text;
- keyboard helpers and a headless CalendarApp run (Right/PageDown move the
  selection and month, host focus moves with the date);
- layout bounds/no-overlap at 1×/2× text and comfortable/compact density for
  the range grid/cells/actions, date and time fields, offset text and color
  sections;
- deterministic goldens: light, dark, light compact, light 200 % text.

| Command | Result |
|---|---|
| `./scripts/ui-test.sh --tcc --filter pickers` | PASS |
| `./scripts/ui-test.sh --llvm --filter pickers` | PASS |
| `./scripts/ui-test.sh --llvm --filter pickers --sanitize=address,undefined` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter inputs` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter inputs` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter forms` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter forms` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter overlays` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter overlays` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter navigation` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter navigation` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter dashboard` | PASS (0 audit errors; custom panel 1440/640) |
| `./scripts/ui-test.sh --llvm --no-build --filter dashboard` | PASS (0 audit errors) |
| `./scripts/ui-test.sh --tcc --no-build --filter settings` | PASS (0 audit errors) |
| `./scripts/ui-test.sh --llvm --no-build --filter settings` | PASS (0 audit errors) |
| `./scripts/ui-test.sh --tcc --no-build --filter kit` | PASS (73 metadata entries) |
| `./scripts/ui-test.sh --llvm --no-build --filter kit` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter design` | PASS |
| `./scripts/ui-test.sh --llvm --no-build --filter design` | PASS |
| `./scripts/ui-test.sh --tcc --no-build --filter dashboard_tour` | PASS (screenshots regenerated) |
| `./scripts/ui-test.sh --tcc --filter '*'` | PASS |
| `./scripts/ui-test.sh --llvm --filter '*'` | PASS |
| `./scripts/ui-catalog.sh --check` | OK |
| `./scripts/ui-lint.sh` | PASS (0 findings) |
| `./scripts/ui-lint.sh --fixtures` | PASS |
| `./scripts/ui-api-index.sh --check` | OK (476 declarations) |

Logs are in `logs/`. Full-suite logs are `logs/full-tcc.log` and
`logs/full-llvm.log`.

## 5. Visual evidence

Pickers goldens (`goldens/`, hashes in `goldens/pickers-sha256.txt`):

- `pickers_light_1x.png` — dashboard date range with start/end and in-range
  highlight, open DatePicker, open TimePicker, token and custom color states.
- `pickers_dark_1x.png` — same structure with dark tokens.
- `pickers_light_compact_1x.png` — compact density, no overlap/clipping.
- `pickers_light_text200_1x.png` — 200 % text; date range and TimePicker stay
  legible; the DatePicker is closed and the Date/time section stacks so two
  popovers cannot overlap each other.

Dashboard evidence:

- `dashboard/overview_custom_range.png` — real Dashboard with the Custom range
  button active, range panel open, start/end/in-range highlights and
  Cancel/Apply actions, with charts/KPIs/table below unaffected.

All four picker goldens and the dashboard custom-range screenshot were opened
and inspected. The 1×/compact/dark images show no clipped text or overlapping
interactive targets. The 200 % image was adjusted from an earlier draft where
two popovers overlapped; the final layout stacks them and is clean.

## 6. Limitations

- Dates are civil Gregorian values only; no timezone database, named zones,
  local time or DST rules. TimePicker is UTC/fixed-offset only by design.
- Calendar is a single six-week month grid; no multi-month or dual-calendar
  range view.
- Range hover preview is the controlled `hover` prop; mapping pointer hover to
  an app command remains host/app work.
- ColorPicker custom colors are rendered as hex text, not an arbitrary color
  fill, because `Style.background` accepts `ColorToken` only. Token swatches do
  render their actual token colors.
- Settings appearance keeps its existing accent swatches; no ColorPicker was
  added there.
- Native GTK command routing remains the existing host integration follow-up.
- `DateRangePicker`'s inline Cancel/Apply/Open button keys use distinct nested
  IDs to avoid duplicate `btn_label` keys in the semantics tree.

## 7. Parent review fix (2026-12-04)

The first picker field drew a literal `v` chevron outside the field border because
the row's fill-width value did not reserve space for the trailing child. The
decoration was removed (the whole field remains the command/focus target), and all
four picker goldens were regenerated. The evidence hashes now match the final
fixtures. A TCC pickers build hit one nondeterministic `array of incomplete type`
translation failure; an immediate rerun and a rerun with the same `FILE_ORDER_SEED`
both passed, and the final TCC/LLVM picker and dashboard runs are green.
