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
