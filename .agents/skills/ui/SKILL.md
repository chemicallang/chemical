# Chemical UI components (P4.1)

Use components from `ui_kit`; they are pure `ViewBuilder` functions with
metadata in `components()`. All visual values are tokens.

## Badge
Compact status/category label.
Props: label, tone, size, test_id
Examples:
- Primary: `let n = badge(b, key("badge"), BadgeProps.make("New", BadgeTone.Primary))`
- Danger: `let n = badge(b, key("badge"), BadgeProps.make("Error", BadgeTone.Danger, BadgeSize.Sm))`

## Divider
Horizontal or vertical separator.
Props: axis, inset, test_id
Examples:
- Horizontal: `let n = divider(b, key("div"), DividerProps.make())`
- Vertical: `let n = divider(b, key("div"), DividerProps.make(DividerAxis.Vertical))`

## Card
Token-styled raised surface with free-form children.
Props: label, padding, elevation, test_id
Examples:
- Basic: `let c = card(b, key("card"), CardProps.make("Account")); b.child(c, b.text(key("t"), "Ada", Style.new().text(TextRole.Body)))`
- Compact: `let c = card(b, key("card"), CardProps.make("", Space.MD, Elevation.Medium))`

## Text
Token-styled text run.
Props: text, role, tone, align, wrap, test_id
Examples:
- Body: `let n = kit_text(b, key("t"), TextProps.make("Hello"))`
- Wrap: `let n = kit_text(b, key("t"), TextProps.make("Long text", TextRole.Body, ColorToken.OnSurface, TextAlign.Start, WrapMode.Wrap))`

## Heading
Semantic heading levels H1-H4.
Props: text, level, test_id
Examples:
- H2: `let n = heading(b, key("h"), HeadingProps.make("Title"))`
- H4: `let n = heading(b, key("h"), HeadingProps.make("Small", 4u8))`

## Label
Form/field label text.
Props: text, tone, test_id
Examples:
- Label: `let n = label(b, key("l"), LabelProps.make("Email"))`
- Muted: `let n = label(b, key("l"), LabelProps.make("Hint", ColorToken.OnSurfaceFaint))`

## Icon
Token-tinted icon with accessible label.
Props: icon, label, size, tone, test_id
Examples:
- Search: `let n = icon(b, key("i"), IconProps.make(ui_icons::find("search")!, "Search"))`
- Large: `let n = icon(b, key("i"), IconProps.make(ui_icons::find("settings")!, "Settings", Space.LG))`

## Image
Token-framed image with alt text and fit.
Props: src, alt, fit, width, height, radius, test_id
Examples:
- Cover: `let n = kit_image(b, key("img"), ImageProps.make(ImageSource.Path("asset.png"), "Preview"))`
- Rounded: `let n = kit_image(b, key("img"), ImageProps.make(ImageSource.Path("asset.png"), "Preview", ImageFit.Contain, 64.0f, 64.0f, Radius.Full))`

## Avatar
Circular image with accessible name.
Props: src, label, size, test_id
Examples:
- Mina: `let n = avatar(b, key("av"), AvatarProps.make(ImageSource.Path("avatar.png"), "Mina Lee"))`
- Large: `let n = avatar(b, key("av"), AvatarProps.make(ImageSource.Path("avatar.png"), "Ada Chen", 48.0f))`

## Spacer
Token-sized axis spacer.
Props: axis, size, test_id
Examples:
- Vertical: `let n = spacer(b, key("s"), SpacerProps.make())`
- Horizontal: `let n = spacer(b, key("s"), SpacerProps.make(Axis.Horizontal, Space.LG))`

## Surface
Tone-only surface container with free children.
Props: tone, padding, radius, test_id
Examples:
- Raised: `let n = surface(b, key("s"), SurfaceProps.make())`
- Sunken: `let n = surface(b, key("s"), SurfaceProps.make(SurfaceTone.Sunken, Space.MD, Radius.MD))`

## Skeleton
Static or animated loading placeholder; motion respects reduced-motion.
Props: width, height, radius, test_id, animated
Examples:
- Animated: `let n = skeleton(b, key("sk"), SkeletonProps.make(120.0f, 12.0f, Radius.SM, "", true))`
- Static: `let n = skeleton(b, key("sk"), SkeletonProps.make(160.0f, 48.0f, Radius.MD, "", false))`

## Link
Link-styled text with destination metadata.
Props: text, href, test_id
Examples:
- Link: `let n = link(b, key("ln"), LinkProps.make("Documentation", "https://example.com"))`
- Short: `let n = link(b, key("ln"), LinkProps.make("Docs", "#docs"))`

## Code
Inline code text on a sunken surface.
Props: text, test_id
Examples:
- Code: `let n = code(b, key("c"), CodeProps.make("--focus-width: 2px;"))`
- Short: `let n = code(b, key("c"), CodeProps.make("fn()"))`

## Button
Command-backed action button with variants and states.
Props: label, command, variant, size, icon, loading, disabled, test_id
Examples:
- Primary: `let n = button(b, key("save"), ButtonProps.make("Save", CommandId.make(1u32), ButtonVariant.Primary))`
- Danger: `let n = button(b, key("delete"), ButtonProps.make("Delete", CommandId.make(2u32), ButtonVariant.Danger, ControlSize.Sm))`

## IconButton
Command-backed icon-only action.
Props: icon, label, command, variant, size, disabled, test_id
Examples:
- Settings: `let n = icon_button(b, key("settings"), IconButtonProps.make(IconId.make(1u32), "Settings", CommandId.make(3u32)))`
- Danger: `let n = icon_button(b, key("trash"), IconButtonProps.make(IconId.make(2u32), "Delete", CommandId.make(4u32), ButtonVariant.Danger))`

## Toggle
Command-backed toggle row.
Props: label, command, checked, disabled, test_id
Examples:
- Toggle: `let n = toggle(b, key("t"), ToggleProps.make("Enabled", CommandId.make(5u32), true))`
- Disabled: `let n = toggle(b, key("t"), ToggleProps.make("Locked", CommandId.make(6u32), false, true))`

## Checkbox
Command-backed checkbox.
Props: label, command, checked, disabled, test_id
Examples:
- Checkbox: `let n = checkbox(b, key("c"), CheckboxProps.make("Remember", CommandId.make(7u32), true))`
- Disabled: `let n = checkbox(b, key("c"), CheckboxProps.make("Locked", CommandId.make(8u32), false, true))`

## Radio
Single radio option; RadioGroup coordinates selection.
Props: label, command, selected, disabled, test_id
Examples:
- Radio: `let n = radio(b, key("r"), RadioProps.make("Option A", CommandId.make(9u32), true))`
- Disabled: `let n = radio(b, key("r"), RadioProps.make("Locked", CommandId.make(10u32), false, true))`

## RadioGroup
Exclusive radio group with one command per option.
Props: label, options, selected, command_base, disabled, test_id
Examples:
- Group: `let n = radio_group(b, key("rg"), RadioGroupProps.make("Choice", options, 0u32, CommandId.make(20u32)))`
- Disabled: `let n = radio_group(b, key("rg"), RadioGroupProps.make("Choice", options, 1u32, CommandId.make(30u32), true))`

## Switch
Command-backed switch row.
Props: label, command, checked, disabled, test_id
Examples:
- On: `let n = switch_control(b, key("s"), SwitchProps.make("Notifications", CommandId.make(40u32), true))`
- Off: `let n = switch_control(b, key("s"), SwitchProps.make("Notifications", CommandId.make(41u32), false))`

## Slider
Command-backed clamped/stepped value slider.
Props: label, value, min_value, max_value, step, command, disabled, test_id
Examples:
- Slider: `let n = slider(b, key("sl"), SliderProps.make("Volume", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(50u32)))`
- Disabled: `let n = slider(b, key("sl"), SliderProps.make("Volume", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(51u32), true))`

## SegmentedControl
Horizontal exclusive segmented options.
Props: options, selected, command_base, disabled, test_id
Examples:
- Segments: `let n = segmented_control(b, key("seg"), SegmentedControlProps.make(options, 0u32, CommandId.make(60u32)))`
- Disabled: `let n = segmented_control(b, key("seg"), SegmentedControlProps.make(options, 1u32, CommandId.make(70u32), true))`

## ToggleGroup
Single or multiple toggle group with one command per option.
Props: options, selected_mask, command_base, multiple, disabled, test_id
Examples:
- Group: `let n = toggle_group(b, key("tg"), ToggleGroupProps.make(options, 1u32, CommandId.make(80u32)))`
- Multiple: `let n = toggle_group(b, key("tg"), ToggleGroupProps.make(options, 3u32, CommandId.make(90u32), true))`

## TextInput
Controlled single-line text field over the P2.4 edit core.
Props: label, value, command, change_command, clear_command, placeholder, hint, error, prefix, suffix, max_length, show_count, clearable, read_only, disabled, secure, required, invalid, test_id
Examples:
- Name: `let n = text_input(b, key("name"), TextInputProps.make("Name", "Ada", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(3u32), "Type your name", "Hint"))`
- Error: `let n = text_input(b, key("email"), TextInputProps.make("Email", "bad", CommandId.make(4u32), CommandId.make(5u32), CommandId.make(6u32), "Email", "", "Enter a valid email", "", "", 64u32, true, false, false, false, false, true, true))`

## TextArea
Multiline controlled text field with newline and wrap support.
Props: label, value, command, change_command, clear_command, rows, placeholder, hint, error, max_length, show_count, read_only, disabled, required, invalid, test_id
Examples:
- Notes: `let n = text_area(b, key("notes"), TextInputProps.make("Notes", "Line one\nLine two", CommandId.make(10u32), CommandId.make(11u32), CommandId.make(0u32)), 3u32)`
- Error: `let n = text_area(b, key("notes"), TextInputProps.make("Notes", "", CommandId.make(12u32), CommandId.make(13u32), CommandId.make(0u32), "", "", "Required", "", "", 0u32, false, false, false, false, false, true, true), 4u32)`

## SearchField
Search field with prefix and clear command.
Props: label, value, command, change_command, clear_command, placeholder, hint, error, max_length, show_count, read_only, disabled, test_id
Examples:
- Search: `let n = search_field(b, key("search"), TextInputProps.make("Search", "chemical", CommandId.make(20u32), CommandId.make(21u32), CommandId.make(22u32), "Search"))`
- Empty: `let n = search_field(b, key("search"), TextInputProps.make("Search", "", CommandId.make(23u32), CommandId.make(24u32), CommandId.make(25u32), "Search docs"))`

## PasswordField
Secure text field; values are always redacted.
Props: label, value, command, change_command, clear_command, placeholder, hint, error, max_length, show_count, read_only, disabled, required, invalid, test_id
Examples:
- Password: `let n = password_field(b, key("password"), TextInputProps.make("Password", "hunter2", CommandId.make(30u32), CommandId.make(31u32), CommandId.make(0u32), "Password"))`
- Required: `let n = password_field(b, key("password"), TextInputProps.make("Password", "", CommandId.make(32u32), CommandId.make(33u32), CommandId.make(0u32), "Password", "", "Required", "", "", 0u32, false, false, false, false, false, true, false))`

## NumberField
Numeric text field with min/max/step validation metadata.
Props: label, value, command, change_command, clear_command, min_value, max_value, step, placeholder, hint, error, invalid, disabled, read_only, required, test_id
Examples:
- Count: `let n = number_field(b, key("count"), NumberFieldProps.make(TextInputProps.make("Count", "42", CommandId.make(40u32), CommandId.make(41u32), CommandId.make(0u32), "0"), 0.0f, 100.0f, 1.0f))`
- Invalid: `let n = number_field(b, key("count"), NumberFieldProps.make(TextInputProps.make("Count", "abc", CommandId.make(42u32), CommandId.make(43u32), CommandId.make(0u32), "0"), 0.0f, 100.0f, 1.0f, true))`

## Form
Form container with title, description, body slot and Role.Form semantics.
Props: title, description, surface, disabled, read_only, test_id
Examples:
- Form: `let f = form(b, key_of("form", 1u64), FormProps.make("Profile", "Update your details"))`
- Plain: `let f = form(b, key_of("form", 2u64), FormProps.make("Filters", "", false))`

## FormSection
Titled form section that groups related fields with Role.Group semantics.
Props: title, description, test_id
Examples:
- Identity: `let s = form_section(b, key_of("identity", 1u64), FormSectionProps.make("Identity", "Public profile fields"))`

## FormField
Text-input field composition with required/optional marker, help/error text, autofocus intent and label/description relations.
Props: input, optional, autofocus, multiline, rows, test_id
Examples:
- Required: `let f = form_field(b, key("name"), FormFieldProps.make(TextInputProps.make("Display name", "Ada", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(0u32), "", "Visible to teammates"), false, true))`
- Optional: `let f = form_field(b, key("role"), FormFieldProps.make(TextInputProps.make("Role", "Engineer", CommandId.make(3u32), CommandId.make(4u32), CommandId.make(0u32)), true))`

## FormActions
Submit/cancel command row for a form with disabled states and alignment.
Props: submit_label, submit_command, cancel_label, cancel_command, submit_disabled, cancel_disabled, submit_variant, align, test_id
Examples:
- Save: `let a = form_actions(b, key("actions"), FormActionsProps.make("Save", CommandId.make(10u32), CommandId.make(11u32), "Cancel"))`
- Destructive: `let a = form_actions(b, key("actions"), FormActionsProps.make("Delete", CommandId.make(12u32), CommandId.make(13u32), "Keep", false, false, ButtonVariant.Danger))`

## FormErrorSummary
Dismissible validation summary that reuses Alert and lists each field error with an optional focus command.
Props: errors, title, body, close_command, test_id
Examples:
- Errors: `let s = form_error_summary(b, key("errors"), FormErrorSummaryProps.make(errors, CommandId.make(0u32)))`
- Dismiss: `let s = form_error_summary(b, key("errors"), FormErrorSummaryProps.make(errors, CommandId.make(20u32), "Fix these fields"))`

## Menu
Anchored menu with sections, shortcuts, checked/danger/disabled items and command dispatch.
Props: anchor, open, items, close_command, selected, width, placement, test_id
Examples:
- Menu: `let n = menu(b, key("menu"), MenuProps.make(anchor, true, items, CommandId.make(1u32), 0u32))`
- Closed: `let n = menu(b, key("menu"), MenuProps.make(anchor, false, items, CommandId.make(2u32)))`

## Popover
Anchored popover with placement, flip/clamp, modal focus trap and command close.
Props: anchor, open, close_command, placement, gap, width, modal, test_id
Examples:
- Popover: `let n = popover(b, key("pop"), PopoverProps.make(anchor, true, CommandId.make(3u32)))`
- Modal: `let n = popover(b, key("pop"), PopoverProps.make(anchor, true, CommandId.make(4u32), OverlayPlacement.BottomStart, 6.0f, 260.0f, true))`

## Tooltip
Hover/focus tooltip with deterministic delay, placement and max width.
Props: anchor, visible, text, placement, gap, max_width, delay_ms, shown_at_ms, test_id
Examples:
- Tooltip: `let n = tooltip(b, key("tip"), TooltipProps.make(anchor, true, "Tooltip content"))`
- Delayed: `let n = tooltip(b, key("tip"), TooltipProps.make(anchor, true, "Delayed", OverlayPlacement.TopStart, 6.0f, 220.0f, 500u32, 0.0))`

## CommandPalette
Searchable command palette with groups, shortcuts, empty state and command dispatch.
Props: open, query, commands, anchor, selected, width, placement, test_id
Examples:
- Palette: `let n = command_palette(b, key("palette"), CommandPaletteProps.make(true, "file", commands, anchor))`
- Empty: `let n = command_palette(b, key("palette"), CommandPaletteProps.make(true, "zzz", commands, anchor))`

## Dialog
Modal dialog with title, description, scrollable body, actions and scrim.
Props: open, title, description, actions, close_command, width, body_height, danger, modal, scrim, test_id
Examples:
- Dialog: `let d = dialog(b, key("dialog"), DialogProps.make(true, "Edit profile", "Update your details", actions, CommandId.make(1u32)))`
- Danger: `let d = confirm_dialog(b, key("confirm"), DialogProps.make(true, "Delete item", "Cannot be undone", actions, CommandId.make(2u32), 420.0f, 160.0f, true))`

## AlertDialog
Alert dialog variant with a modal scrim and explicit actions.
Props: open, title, description, actions, close_command, width, body_height, danger, modal, scrim, test_id
Examples:
- Alert: `let d = alert_dialog(b, key("alert"), DialogProps.make(true, "Heads up", "Something happened", actions, CommandId.make(3u32)))`

## ConfirmDialog
Confirmation dialog with danger styling and explicit confirm/cancel actions.
Props: open, title, description, actions, close_command, width, body_height, danger, modal, scrim, test_id
Examples:
- Confirm: `let d = confirm_dialog(b, key("confirm"), DialogProps.make(true, "Delete item", "Cannot be undone", actions, CommandId.make(4u32)))`

## Sheet
Side or bottom sheet with size, scrim, modal focus trap and actions.
Props: open, side, size, title, description, actions, close_command, body_height, modal, scrim, test_id
Examples:
- Sheet: `let s = sheet(b, key("sheet"), SheetProps.make(true, SheetSide.Right, 240.0f, "Filters", "Choose filters", actions, CommandId.make(5u32)))`
- Bottom: `let s = sheet(b, key("sheet"), SheetProps.make(true, SheetSide.Bottom, 180.0f, "Details", "", actions, CommandId.make(6u32)))`

## Toast
Single toast row with tone, body, action and close command.
Props: title, body, tone, action_label, action_command, close_command, duration_ms, shown_at_ms, paused, test_id
Examples:
- Toast: `let t = toast(b, key("toast"), ToastData.make("Saved", "All changes saved", ToastTone.Success, "Undo", CommandId.make(7u32), CommandId.make(8u32)))`

## ToastHost
Bounded toast stack with deterministic auto-dismiss metadata and live-region rows.
Props: toasts, max_visible, placement, test_id
Examples:
- Stack: `let t = toast_host(b, key("toasts"), ToastHostProps.make(toasts, 3u32))`

## Scrim
Full-window scrim overlay used by modal surfaces.
Props: open
Examples:
- Scrim: `let n = scrim(b, key("scrim"), true)`

## Grid
Token-gap grid layout with fixed/fractional/auto tracks.
Props: columns, rows, gap, test_id
Examples:
- Grid: `let n = layout_grid(b, key("grid"), GridProps.make(cols, rows))`

## Wrap
Wrapping layout row with token gap and alignment.
Props: gap, align, test_id
Examples:
- Wrap: `let n = layout_wrap(b, key("wrap"), WrapProps.make())`

## SplitPane
Controlled two-pane split with keyboard/pointer ratio helper and minimum sizes.
Props: axis, ratio, command, min_ratio, max_ratio, step, test_id
Examples:
- Split: `let s = split_pane(b, key("split"), SplitPaneProps.make(SplitAxis.Horizontal, 0.5f, CommandId.make(1u32)))`

## Sidebar
Collapsible sectioned navigation with active/disabled items and keyboard navigation.
Props: collapsed, sections, toggle_command, width, test_id
Examples:
- Sidebar: `let s = sidebar(b, key("sidebar"), SidebarProps.make(false, sections, CommandId.make(2u32)))`
- Collapsed: `let s = sidebar(b, key("sidebar"), SidebarProps.make(true, sections, CommandId.make(3u32)))`

## Shell
Responsive page shell with header, nav, content, aside and footer slots.
Props: title, sidebar_collapsed, show_aside, test_id
Examples:
- Shell: `let s = shell(b, key("shell"), ShellProps.make("App"))`

## Tabs
Controlled tabs with badges, wrap/overflow behavior and arrow/Home/End selection.
Props: selected, items, test_id
Examples:
- Tabs: `let n = tabs(b, key("tabs"), TabsProps.make(0u32, tabs_list))`

## Navbar
Responsive top navigation with active/disabled links.
Props: title, items, test_id
Examples:
- Navbar: `let n = navbar(b, key("nav"), NavbarProps.make("App", items))`

## Breadcrumb
Breadcrumb trail with max-item truncation and ellipsis.
Props: items, max_items, test_id
Examples:
- Breadcrumb: `let n = breadcrumb(b, key("crumbs"), BreadcrumbProps.make(items, 3u32))`

## Pagination
Bounded page navigation with previous/next and numbered page commands.
Props: page, page_count, command_base, test_id
Examples:
- Pagination: `let n = pagination(b, key("pages"), PaginationProps.make(2u32, 20u32, CommandId.make(4u32)))`

## Toolbar
Wrapping command toolbar with disabled actions.
Props: items, test_id
Examples:
- Toolbar: `let n = toolbar(b, key("toolbar"), ToolbarProps.make(items))`

## StatusBar
Compact status strip with live-region semantics.
Props: items, test_id
Examples:
- StatusBar: `let n = status_bar(b, key("status"), StatusBarProps.make(items))`

## VirtualList
Fixed or variable-height virtual list; only visible plus overscan items are built.
Props: row_height, viewport_height, offset_y, selected, overscan, variable, test_id
Examples:
- Virtual list: `let n = virtual_list_view(b, key("list"), source, VirtualListProps.make(28.0f, 320.0f, offset))`

## Table
Virtualized table with sticky header, columns, sort/filter source hooks, selection and horizontal/vertical scroll offsets.
Props: columns, row_height, header_height, viewport_height, offset_y, offset_x, selected, overscan, test_id
Examples:
- Table: `let n = table_view(b, key("table"), source, TableProps.make(columns))`

## Tree
Virtualized flattened tree rows with expand/collapse source state and selection.
Props: row_height, viewport_height, offset_y, selected, overscan, test_id
Examples:
- Tree: `let n = tree_view(b, key("tree"), source, TreeProps.make())`

## Calendar
Month grid with weekday headers, selected/today/outside-month cells, min/max bounds and controlled keyboard navigation helpers.
Props: month, selected, today, min_date, max_date, command_base, prev_command, next_command, show_outside, invalid, disabled, test_id
Examples:
- Month: `let n = calendar(b, key("cal"), CalendarProps.make(month, selected, today, min_date, max_date, CommandId.make(100u32), CommandId.make(200u32), CommandId.make(201u32)))`
- Bounded: `let n = calendar(b, key("cal"), CalendarProps.make(month, selected, today, min_date, max_date, CommandId.make(110u32), CommandId.make(210u32), CommandId.make(211u32), false, false, true))`

## DatePicker
Controlled date field with an anchored calendar popover, ISO value and UTC-only civil date model.
Props: label, value, month, open, min_date, max_date, command_base, prev_command, next_command, open_command, close_command, show_outside, invalid, disabled, test_id
Examples:
- Date: `let n = date_picker(b, key("date"), DatePickerProps.make("Start date", value, month, true, min_date, max_date, CommandId.make(300u32), CommandId.make(400u32), CommandId.make(401u32), CommandId.make(402u32), CommandId.make(403u32)))`
- Invalid: `let n = date_picker(b, key("date"), DatePickerProps.make("Start date", value, month, false, min_date, max_date, CommandId.make(310u32), CommandId.make(410u32), CommandId.make(411u32), CommandId.make(412u32), CommandId.make(413u32), true, true, false))`

## DateRangePicker
Controlled start/end range panel with order validation, preview hover and open/apply/cancel commands.
Props: label, start, end, hover, month, open, min_date, max_date, command_base, prev_command, next_command, open_command, apply_command, cancel_command, show_outside, invalid, disabled, test_id
Examples:
- Range: `let n = date_range_picker(b, key("range"), DateRangePickerProps.make("Date range", start, end, hover, month, true, min_date, max_date, CommandId.make(500u32), CommandId.make(600u32), CommandId.make(601u32), CommandId.make(602u32), CommandId.make(603u32), CommandId.make(604u32)))`
- Invalid: `let n = date_range_picker(b, key("range"), DateRangePickerProps.make("Date range", end, start, hover, month, true, min_date, max_date, CommandId.make(510u32), CommandId.make(610u32), CommandId.make(611u32), CommandId.make(612u32), CommandId.make(613u32), CommandId.make(614u32)))`

## TimePicker
Controlled hour/minute picker with 12/24-hour display, minute step, fixed UTC offset and validation.
Props: label, value, format, minute_step, offset_minutes, open, command_base, open_command, close_command, invalid, disabled, test_id
Examples:
- 24-hour: `let n = time_picker(b, key("time"), TimePickerProps.make("Start time", value, TimeFormat.H24, 15u8, 0i32, true, CommandId.make(700u32), CommandId.make(701u32), CommandId.make(702u32)))`
- 12-hour offset: `let n = time_picker(b, key("time"), TimePickerProps.make("Start time", value, TimeFormat.H12, 30u8, 330i32, false, CommandId.make(710u32), CommandId.make(711u32), CommandId.make(712u32)))`

## ColorPicker
Token swatches plus a controlled custom #RRGGBB/rgb() field with parse validation and command dispatch.
Props: label, value, selected_token, tokens, command_base, input, invalid, disabled, test_id
Examples:
- Tokens: `let n = color_picker(b, key("color"), ColorPickerProps.make("Accent", "", 0i32, tokens, CommandId.make(800u32), input))`
- Custom: `let n = color_picker(b, key("color"), ColorPickerProps.make("Accent", "#1D4ED8", -1i32, tokens, CommandId.make(810u32), input, false, false))`

## Alert
Inline alert with tone, variant, icon, action and dismiss command.
Props: title, action_command, close_command, body, tone, variant, size, icon, action_label, test_id
Examples:
- Success: `let n = alert(b, key("alert"), AlertProps.make("Saved", CommandId.make(1u32), CommandId.make(2u32), "All changes saved", FeedbackTone.Success, FeedbackVariant.Soft, ControlSize.Md, "✓", "Undo"))`
- Danger: `let n = alert(b, key("alert"), AlertProps.make("Failed", CommandId.make(3u32), CommandId.make(4u32), "Retry the request", FeedbackTone.Danger, FeedbackVariant.Outline, ControlSize.Sm, "!", "Retry"))`

## Callout
Non-modal callout for contextual guidance with tone and variant.
Props: title, body, tone, variant, size, icon, test_id
Examples:
- Info: `let n = callout(b, key("callout"), CalloutProps.make("Tip", "Use keyboard shortcuts", FeedbackTone.Info))`
- Warning: `let n = callout(b, key("callout"), CalloutProps.make("Careful", "This cannot be undone", FeedbackTone.Warning, FeedbackVariant.Outline, ControlSize.Sm, "!"))`

## ProgressBar
Determinate or indeterminate progress bar with value and busy semantics.
Props: value, max_value, indeterminate, label, value_label, show_value, tone, height, test_id
Examples:
- Determinate: `let n = progress_bar(b, key("progress"), ProgressBarProps.make(40.0f, 100.0f, false, "Upload"))`
- Indeterminate: `let n = progress_bar(b, key("progress"), ProgressBarProps.make(0.0f, 100.0f, true, "Syncing", "", false))`

## Spinner
Indeterminate loading spinner; rotation stops under reduced-motion.
Props: size, label, tone, animated, test_id
Examples:
- Loading: `let n = spinner(b, key("spinner"), SpinnerProps.make(24.0f, "Loading"))`
- Static: `let n = spinner(b, key("spinner"), SpinnerProps.make(16.0f, "Syncing", FeedbackTone.Neutral, false))`

## EmptyState
Centered empty-state card with icon, copy and optional action.
Props: title, action_command, body, icon, action_label, test_id
Examples:
- Empty: `let n = empty_state(b, key("empty"), EmptyStateProps.make("No results", CommandId.make(5u32), "Try another search", "○", "Reset"))`
- No action: `let n = empty_state(b, key("empty"), EmptyStateProps.make("No data", CommandId.make(0u32)))`

## ErrorState
Error card with details and retry action; assertive live region.
Props: title, retry_command, body, details, retry_label, test_id
Examples:
- Error: `let n = error_state(b, key("error"), ErrorStateProps.make("Request failed", CommandId.make(6u32), "Check your connection", "HTTP 503"))`
- No retry: `let n = error_state(b, key("error"), ErrorStateProps.make("Unavailable", CommandId.make(0u32), "Try again later"))`

## Stat
Label/value/delta metric with semantic value and delta tone.
Props: label, value, delta, delta_tone, size, test_id
Examples:
- Revenue: `let n = stat(b, key("stat"), StatProps.make("Revenue", "$42k", "+12%", StatDeltaTone.Positive))`
- Negative: `let n = stat(b, key("stat"), StatProps.make("Churn", "2.4%", "+0.3%", StatDeltaTone.Negative, ControlSize.Sm))`

## Kbd
Keyboard shortcut keycap text.
Props: text, test_id
Examples:
- Shortcut: `let n = kbd(b, key("kbd"), KbdProps.make("Ctrl + K"))`
- Escape: `let n = kbd(b, key("kbd"), KbdProps.make("Esc"))`

## StatusDot
Tone-colored status dot with optional label and pulse.
Props: tone, label, pulse, test_id
Examples:
- Online: `let n = status_dot(b, key("dot"), StatusDotProps.make(FeedbackTone.Success, "Online"))`
- Warning: `let n = status_dot(b, key("dot"), StatusDotProps.make(FeedbackTone.Warning, "Degraded", true))`
