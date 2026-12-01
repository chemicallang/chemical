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
Static loading placeholder with no animation.
Props: width, height, radius, test_id
Examples:
- Line: `let n = skeleton(b, key("sk"), SkeletonProps.make())`
- Block: `let n = skeleton(b, key("sk"), SkeletonProps.make(160.0f, 48.0f, Radius.MD))`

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
