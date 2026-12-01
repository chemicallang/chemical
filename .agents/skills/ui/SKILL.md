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
