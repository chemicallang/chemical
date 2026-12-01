# Component catalog (P4.1)

## Badge

Compact status/category label.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `tone` | `BadgeTone` | false | `Neutral` |
| `size` | `BadgeSize` | false | `Md` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Primary**

```chemical
let n = badge(b, key("badge"), BadgeProps.make("New", BadgeTone.Primary))
```

**Danger**

```chemical
let n = badge(b, key("badge"), BadgeProps.make("Error", BadgeTone.Danger, BadgeSize.Sm))
```

## Divider

Horizontal or vertical separator.

| prop | type | required | default |
|---|---|---|---|
| `axis` | `DividerAxis` | false | `Horizontal` |
| `inset` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Horizontal**

```chemical
let n = divider(b, key("div"), DividerProps.make())
```

**Vertical**

```chemical
let n = divider(b, key("div"), DividerProps.make(DividerAxis.Vertical))
```

## Card

Token-styled raised surface with free-form children.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | false | `` |
| `padding` | `Space` | false | `LG` |
| `elevation` | `Elevation` | false | `Low` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Basic**

```chemical
let c = card(b, key("card"), CardProps.make("Account")); b.child(c, b.text(key("t"), "Ada", Style.new().text(TextRole.Body)))
```

**Compact**

```chemical
let c = card(b, key("card"), CardProps.make("", Space.MD, Elevation.Medium))
```

## Text

Token-styled text run.

| prop | type | required | default |
|---|---|---|---|
| `text` | `string_view` | true | `` |
| `role` | `TextRole` | false | `Body` |
| `tone` | `ColorToken` | false | `OnSurface` |
| `align` | `TextAlign` | false | `Start` |
| `wrap` | `WrapMode` | false | `NoWrap` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Body**

```chemical
let n = kit_text(b, key("t"), TextProps.make("Hello"))
```

**Wrap**

```chemical
let n = kit_text(b, key("t"), TextProps.make("Long text", TextRole.Body, ColorToken.OnSurface, TextAlign.Start, WrapMode.Wrap))
```

## Heading

Semantic heading levels H1-H4.

| prop | type | required | default |
|---|---|---|---|
| `text` | `string_view` | true | `` |
| `level` | `u8` | false | `2` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**H2**

```chemical
let n = heading(b, key("h"), HeadingProps.make("Title"))
```

**H4**

```chemical
let n = heading(b, key("h"), HeadingProps.make("Small", 4u8))
```

## Label

Form/field label text.

| prop | type | required | default |
|---|---|---|---|
| `text` | `string_view` | true | `` |
| `tone` | `ColorToken` | false | `OnSurfaceMuted` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Label**

```chemical
let n = label(b, key("l"), LabelProps.make("Email"))
```

**Muted**

```chemical
let n = label(b, key("l"), LabelProps.make("Hint", ColorToken.OnSurfaceFaint))
```

## Icon

Token-tinted icon with accessible label.

| prop | type | required | default |
|---|---|---|---|
| `icon` | `IconId` | true | `` |
| `label` | `string_view` | true | `` |
| `size` | `Space` | false | `MD` |
| `tone` | `ColorToken` | false | `OnSurface` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Search**

```chemical
let n = icon(b, key("i"), IconProps.make(ui_icons::find("search")!, "Search"))
```

**Large**

```chemical
let n = icon(b, key("i"), IconProps.make(ui_icons::find("settings")!, "Settings", Space.LG))
```

## Image

Token-framed image with alt text and fit.

| prop | type | required | default |
|---|---|---|---|
| `src` | `ImageSource` | true | `` |
| `alt` | `string_view` | true | `` |
| `fit` | `ImageFit` | false | `Cover` |
| `width` | `float` | false | `96` |
| `height` | `float` | false | `64` |
| `radius` | `Radius` | false | `MD` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200, missing

Examples:

**Cover**

```chemical
let n = kit_image(b, key("img"), ImageProps.make(ImageSource.Path("asset.png"), "Preview"))
```

**Rounded**

```chemical
let n = kit_image(b, key("img"), ImageProps.make(ImageSource.Path("asset.png"), "Preview", ImageFit.Contain, 64.0f, 64.0f, Radius.Full))
```

## Avatar

Circular image with accessible name.

| prop | type | required | default |
|---|---|---|---|
| `src` | `ImageSource` | true | `` |
| `label` | `string_view` | true | `` |
| `size` | `float` | false | `32` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200, missing

Examples:

**Mina**

```chemical
let n = avatar(b, key("av"), AvatarProps.make(ImageSource.Path("avatar.png"), "Mina Lee"))
```

**Large**

```chemical
let n = avatar(b, key("av"), AvatarProps.make(ImageSource.Path("avatar.png"), "Ada Chen", 48.0f))
```

## Spacer

Token-sized axis spacer.

| prop | type | required | default |
|---|---|---|---|
| `axis` | `Axis` | false | `Vertical` |
| `size` | `Space` | false | `MD` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Vertical**

```chemical
let n = spacer(b, key("s"), SpacerProps.make())
```

**Horizontal**

```chemical
let n = spacer(b, key("s"), SpacerProps.make(Axis.Horizontal, Space.LG))
```

## Surface

Tone-only surface container with free children.

| prop | type | required | default |
|---|---|---|---|
| `tone` | `SurfaceTone` | false | `Raised` |
| `padding` | `Space` | false | `LG` |
| `radius` | `Radius` | false | `LG` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Raised**

```chemical
let n = surface(b, key("s"), SurfaceProps.make())
```

**Sunken**

```chemical
let n = surface(b, key("s"), SurfaceProps.make(SurfaceTone.Sunken, Space.MD, Radius.MD))
```

## Skeleton

Static loading placeholder with no animation.

| prop | type | required | default |
|---|---|---|---|
| `width` | `float` | false | `120` |
| `height` | `float` | false | `12` |
| `radius` | `Radius` | false | `SM` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Line**

```chemical
let n = skeleton(b, key("sk"), SkeletonProps.make())
```

**Block**

```chemical
let n = skeleton(b, key("sk"), SkeletonProps.make(160.0f, 48.0f, Radius.MD))
```

## Link

Link-styled text with destination metadata.

| prop | type | required | default |
|---|---|---|---|
| `text` | `string_view` | true | `` |
| `href` | `string_view` | true | `` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Link**

```chemical
let n = link(b, key("ln"), LinkProps.make("Documentation", "https://example.com"))
```

**Short**

```chemical
let n = link(b, key("ln"), LinkProps.make("Docs", "#docs"))
```

## Code

Inline code text on a sunken surface.

| prop | type | required | default |
|---|---|---|---|
| `text` | `string_view` | true | `` |
| `test_id` | `string_view` | false | `` |

States: default, dark, high-contrast, compact, text200

Examples:

**Code**

```chemical
let n = code(b, key("c"), CodeProps.make("--focus-width: 2px;"))
```

**Short**

```chemical
let n = code(b, key("c"), CodeProps.make("fn()"))
```
