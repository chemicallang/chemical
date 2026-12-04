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

Static or animated loading placeholder; motion respects reduced-motion.

| prop | type | required | default |
|---|---|---|---|
| `width` | `float` | false | `120` |
| `height` | `float` | false | `12` |
| `radius` | `Radius` | false | `SM` |
| `test_id` | `string_view` | false | `` |
| `animated` | `bool` | false | `false` |

States: static, animated, reduced-motion, dark, high-contrast, compact, text200

Examples:

**Animated**

```chemical
let n = skeleton(b, key("sk"), SkeletonProps.make(120.0f, 12.0f, Radius.SM, "", true))
```

**Static**

```chemical
let n = skeleton(b, key("sk"), SkeletonProps.make(160.0f, 48.0f, Radius.MD, "", false))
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

## Button

Command-backed action button with variants and states.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `variant` | `ButtonVariant` | false | `Secondary` |
| `size` | `ControlSize` | false | `Md` |
| `icon` | `u32` | false | `0` |
| `loading` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, pressed, disabled, loading, dark, compact, text200

Examples:

**Primary**

```chemical
let n = button(b, key("save"), ButtonProps.make("Save", CommandId.make(1u32), ButtonVariant.Primary))
```

**Danger**

```chemical
let n = button(b, key("delete"), ButtonProps.make("Delete", CommandId.make(2u32), ButtonVariant.Danger, ControlSize.Sm))
```

## IconButton

Command-backed icon-only action.

| prop | type | required | default |
|---|---|---|---|
| `icon` | `IconId` | true | `` |
| `label` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `variant` | `ButtonVariant` | false | `Secondary` |
| `size` | `ControlSize` | false | `Md` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, pressed, disabled, dark, compact, text200

Examples:

**Settings**

```chemical
let n = icon_button(b, key("settings"), IconButtonProps.make(IconId.make(1u32), "Settings", CommandId.make(3u32)))
```

**Danger**

```chemical
let n = icon_button(b, key("trash"), IconButtonProps.make(IconId.make(2u32), "Delete", CommandId.make(4u32), ButtonVariant.Danger))
```

## Toggle

Command-backed toggle row.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `checked` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, pressed, disabled, checked, dark, compact, text200

Examples:

**Toggle**

```chemical
let n = toggle(b, key("t"), ToggleProps.make("Enabled", CommandId.make(5u32), true))
```

**Disabled**

```chemical
let n = toggle(b, key("t"), ToggleProps.make("Locked", CommandId.make(6u32), false, true))
```

## Checkbox

Command-backed checkbox.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `checked` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, pressed, disabled, checked, dark, compact, text200

Examples:

**Checkbox**

```chemical
let n = checkbox(b, key("c"), CheckboxProps.make("Remember", CommandId.make(7u32), true))
```

**Disabled**

```chemical
let n = checkbox(b, key("c"), CheckboxProps.make("Locked", CommandId.make(8u32), false, true))
```

## Radio

Single radio option; RadioGroup coordinates selection.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `selected` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, pressed, disabled, selected, dark, compact, text200

Examples:

**Radio**

```chemical
let n = radio(b, key("r"), RadioProps.make("Option A", CommandId.make(9u32), true))
```

**Disabled**

```chemical
let n = radio(b, key("r"), RadioProps.make("Locked", CommandId.make(10u32), false, true))
```

## RadioGroup

Exclusive radio group with one command per option.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `options` | `&[string_view]` | true | `` |
| `selected` | `u32` | false | `0` |
| `command_base` | `CommandId` | true | `` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, disabled, selected, dark, compact, text200

Examples:

**Group**

```chemical
let n = radio_group(b, key("rg"), RadioGroupProps.make("Choice", options, 0u32, CommandId.make(20u32)))
```

**Disabled**

```chemical
let n = radio_group(b, key("rg"), RadioGroupProps.make("Choice", options, 1u32, CommandId.make(30u32), true))
```

## Switch

Command-backed switch row.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `checked` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, pressed, disabled, checked, dark, compact, text200

Examples:

**On**

```chemical
let n = switch_control(b, key("s"), SwitchProps.make("Notifications", CommandId.make(40u32), true))
```

**Off**

```chemical
let n = switch_control(b, key("s"), SwitchProps.make("Notifications", CommandId.make(41u32), false))
```

## Slider

Command-backed clamped/stepped value slider.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `float` | true | `` |
| `min_value` | `float` | true | `` |
| `max_value` | `float` | true | `` |
| `step` | `float` | true | `` |
| `command` | `CommandId` | true | `` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, disabled, dark, compact, text200

Examples:

**Slider**

```chemical
let n = slider(b, key("sl"), SliderProps.make("Volume", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(50u32)))
```

**Disabled**

```chemical
let n = slider(b, key("sl"), SliderProps.make("Volume", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(51u32), true))
```

## SegmentedControl

Horizontal exclusive segmented options.

| prop | type | required | default |
|---|---|---|---|
| `options` | `&[string_view]` | true | `` |
| `selected` | `u32` | false | `0` |
| `command_base` | `CommandId` | true | `` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, disabled, selected, dark, compact, text200

Examples:

**Segments**

```chemical
let n = segmented_control(b, key("seg"), SegmentedControlProps.make(options, 0u32, CommandId.make(60u32)))
```

**Disabled**

```chemical
let n = segmented_control(b, key("seg"), SegmentedControlProps.make(options, 1u32, CommandId.make(70u32), true))
```

## ToggleGroup

Single or multiple toggle group with one command per option.

| prop | type | required | default |
|---|---|---|---|
| `options` | `&[string_view]` | true | `` |
| `selected_mask` | `u32` | false | `0` |
| `command_base` | `CommandId` | true | `` |
| `multiple` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, hover, focus, disabled, checked, dark, compact, text200

Examples:

**Group**

```chemical
let n = toggle_group(b, key("tg"), ToggleGroupProps.make(options, 1u32, CommandId.make(80u32)))
```

**Multiple**

```chemical
let n = toggle_group(b, key("tg"), ToggleGroupProps.make(options, 3u32, CommandId.make(90u32), true))
```

## TextInput

Controlled single-line text field over the P2.4 edit core.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `change_command` | `CommandId` | true | `` |
| `clear_command` | `CommandId` | true | `` |
| `placeholder` | `string_view` | false | `` |
| `hint` | `string_view` | false | `` |
| `error` | `string_view` | false | `` |
| `prefix` | `string_view` | false | `` |
| `suffix` | `string_view` | false | `` |
| `max_length` | `u32` | false | `0` |
| `show_count` | `bool` | false | `false` |
| `clearable` | `bool` | false | `false` |
| `read_only` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `secure` | `bool` | false | `false` |
| `required` | `bool` | false | `false` |
| `invalid` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: empty, focus, filled, error, disabled, read-only, secure, clear, count, dark, compact, text200

Examples:

**Name**

```chemical
let n = text_input(b, key("name"), TextInputProps.make("Name", "Ada", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(3u32), "Type your name", "Hint"))
```

**Error**

```chemical
let n = text_input(b, key("email"), TextInputProps.make("Email", "bad", CommandId.make(4u32), CommandId.make(5u32), CommandId.make(6u32), "Email", "", "Enter a valid email", "", "", 64u32, true, false, false, false, false, true, true))
```

## TextArea

Multiline controlled text field with newline and wrap support.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `change_command` | `CommandId` | true | `` |
| `clear_command` | `CommandId` | true | `` |
| `rows` | `u32` | false | `3` |
| `placeholder` | `string_view` | false | `` |
| `hint` | `string_view` | false | `` |
| `error` | `string_view` | false | `` |
| `max_length` | `u32` | false | `0` |
| `show_count` | `bool` | false | `false` |
| `read_only` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `required` | `bool` | false | `false` |
| `invalid` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: empty, focus, filled, error, disabled, read-only, count, dark, compact, text200

Examples:

**Notes**

```chemical
let n = text_area(b, key("notes"), TextInputProps.make("Notes", "Line one\nLine two", CommandId.make(10u32), CommandId.make(11u32), CommandId.make(0u32)), 3u32)
```

**Error**

```chemical
let n = text_area(b, key("notes"), TextInputProps.make("Notes", "", CommandId.make(12u32), CommandId.make(13u32), CommandId.make(0u32), "", "", "Required", "", "", 0u32, false, false, false, false, false, true, true), 4u32)
```

## SearchField

Search field with prefix and clear command.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `change_command` | `CommandId` | true | `` |
| `clear_command` | `CommandId` | true | `` |
| `placeholder` | `string_view` | false | `Search` |
| `hint` | `string_view` | false | `` |
| `error` | `string_view` | false | `` |
| `max_length` | `u32` | false | `0` |
| `show_count` | `bool` | false | `false` |
| `read_only` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: empty, focus, filled, clear, disabled, read-only, dark, compact, text200

Examples:

**Search**

```chemical
let n = search_field(b, key("search"), TextInputProps.make("Search", "chemical", CommandId.make(20u32), CommandId.make(21u32), CommandId.make(22u32), "Search"))
```

**Empty**

```chemical
let n = search_field(b, key("search"), TextInputProps.make("Search", "", CommandId.make(23u32), CommandId.make(24u32), CommandId.make(25u32), "Search docs"))
```

## PasswordField

Secure text field; values are always redacted.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `change_command` | `CommandId` | true | `` |
| `clear_command` | `CommandId` | true | `` |
| `placeholder` | `string_view` | false | `Password` |
| `hint` | `string_view` | false | `` |
| `error` | `string_view` | false | `` |
| `max_length` | `u32` | false | `0` |
| `show_count` | `bool` | false | `false` |
| `read_only` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `required` | `bool` | false | `false` |
| `invalid` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: empty, focus, filled, error, disabled, read-only, secure, dark, compact, text200

Examples:

**Password**

```chemical
let n = password_field(b, key("password"), TextInputProps.make("Password", "hunter2", CommandId.make(30u32), CommandId.make(31u32), CommandId.make(0u32), "Password"))
```

**Required**

```chemical
let n = password_field(b, key("password"), TextInputProps.make("Password", "", CommandId.make(32u32), CommandId.make(33u32), CommandId.make(0u32), "Password", "", "Required", "", "", 0u32, false, false, false, false, false, true, false))
```

## NumberField

Numeric text field with min/max/step validation metadata.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `command` | `CommandId` | true | `` |
| `change_command` | `CommandId` | true | `` |
| `clear_command` | `CommandId` | true | `` |
| `min_value` | `float` | true | `` |
| `max_value` | `float` | true | `` |
| `step` | `float` | true | `` |
| `placeholder` | `string_view` | false | `0` |
| `hint` | `string_view` | false | `` |
| `error` | `string_view` | false | `` |
| `invalid` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `read_only` | `bool` | false | `false` |
| `required` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: empty, focus, filled, error, disabled, read-only, number-invalid, dark, compact, text200

Examples:

**Count**

```chemical
let n = number_field(b, key("count"), NumberFieldProps.make(TextInputProps.make("Count", "42", CommandId.make(40u32), CommandId.make(41u32), CommandId.make(0u32), "0"), 0.0f, 100.0f, 1.0f))
```

**Invalid**

```chemical
let n = number_field(b, key("count"), NumberFieldProps.make(TextInputProps.make("Count", "abc", CommandId.make(42u32), CommandId.make(43u32), CommandId.make(0u32), "0"), 0.0f, 100.0f, 1.0f, true))
```

## Form

Form container with title, description, body slot and Role.Form semantics.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `description` | `string_view` | false | `` |
| `surface` | `bool` | false | `true` |
| `disabled` | `bool` | false | `false` |
| `read_only` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, error, disabled, read-only, dark, compact, text200

Examples:

**Form**

```chemical
let f = form(b, key_of("form", 1u64), FormProps.make("Profile", "Update your details"))
```

**Plain**

```chemical
let f = form(b, key_of("form", 2u64), FormProps.make("Filters", "", false))
```

## FormSection

Titled form section that groups related fields with Role.Group semantics.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `description` | `string_view` | false | `` |
| `test_id` | `string_view` | false | `` |

States: default, dark, compact, text200

Examples:

**Identity**

```chemical
let s = form_section(b, key_of("identity", 1u64), FormSectionProps.make("Identity", "Public profile fields"))
```

## FormField

Text-input field composition with required/optional marker, help/error text, autofocus intent and label/description relations.

| prop | type | required | default |
|---|---|---|---|
| `input` | `TextInputProps` | true | `` |
| `optional` | `bool` | false | `false` |
| `autofocus` | `bool` | false | `false` |
| `multiline` | `bool` | false | `false` |
| `rows` | `u32` | false | `3` |
| `test_id` | `string_view` | false | `` |

States: default, required, optional, error, disabled, read-only, multiline, dark, compact, text200

Examples:

**Required**

```chemical
let f = form_field(b, key("name"), FormFieldProps.make(TextInputProps.make("Display name", "Ada", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(0u32), "", "Visible to teammates"), false, true))
```

**Optional**

```chemical
let f = form_field(b, key("role"), FormFieldProps.make(TextInputProps.make("Role", "Engineer", CommandId.make(3u32), CommandId.make(4u32), CommandId.make(0u32)), true))
```

## FormActions

Submit/cancel command row for a form with disabled states and alignment.

| prop | type | required | default |
|---|---|---|---|
| `submit_label` | `string_view` | true | `` |
| `submit_command` | `CommandId` | true | `` |
| `cancel_label` | `string_view` | false | `Cancel` |
| `cancel_command` | `CommandId` | true | `` |
| `submit_disabled` | `bool` | false | `false` |
| `cancel_disabled` | `bool` | false | `false` |
| `submit_variant` | `ButtonVariant` | false | `Primary` |
| `align` | `Justify` | false | `End` |
| `test_id` | `string_view` | false | `` |

States: default, disabled, dark, compact, text200

Examples:

**Save**

```chemical
let a = form_actions(b, key("actions"), FormActionsProps.make("Save", CommandId.make(10u32), CommandId.make(11u32), "Cancel"))
```

**Destructive**

```chemical
let a = form_actions(b, key("actions"), FormActionsProps.make("Delete", CommandId.make(12u32), CommandId.make(13u32), "Keep", false, false, ButtonVariant.Danger))
```

## FormErrorSummary

Dismissible validation summary that reuses Alert and lists each field error with an optional focus command.

| prop | type | required | default |
|---|---|---|---|
| `errors` | `&[FormError]` | true | `` |
| `title` | `string_view` | false | `Please fix the following errors` |
| `body` | `string_view` | false | `` |
| `close_command` | `CommandId` | true | `` |
| `test_id` | `string_view` | false | `` |

States: empty, errors, dismiss, dark, compact, text200

Examples:

**Errors**

```chemical
let s = form_error_summary(b, key("errors"), FormErrorSummaryProps.make(errors, CommandId.make(0u32)))
```

**Dismiss**

```chemical
let s = form_error_summary(b, key("errors"), FormErrorSummaryProps.make(errors, CommandId.make(20u32), "Fix these fields"))
```

## Menu

Anchored menu with sections, shortcuts, checked/danger/disabled items and command dispatch.

| prop | type | required | default |
|---|---|---|---|
| `anchor` | `NodeId` | true | `` |
| `open` | `bool` | true | `` |
| `items` | `&[MenuEntry]` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `selected` | `u32` | false | `0` |
| `width` | `float` | false | `220` |
| `placement` | `OverlayPlacement` | false | `BottomStart` |
| `test_id` | `string_view` | false | `` |

States: closed, open, hover, focus, selected, disabled, danger, dark, compact, text200

Examples:

**Menu**

```chemical
let n = menu(b, key("menu"), MenuProps.make(anchor, true, items, CommandId.make(1u32), 0u32))
```

**Closed**

```chemical
let n = menu(b, key("menu"), MenuProps.make(anchor, false, items, CommandId.make(2u32)))
```

## Popover

Anchored popover with placement, flip/clamp, modal focus trap and command close.

| prop | type | required | default |
|---|---|---|---|
| `anchor` | `NodeId` | true | `` |
| `open` | `bool` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `placement` | `OverlayPlacement` | false | `BottomStart` |
| `gap` | `float` | false | `6` |
| `width` | `float` | false | `240` |
| `modal` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: closed, open, focus, modal, flip, clamp, dark, compact, text200

Examples:

**Popover**

```chemical
let n = popover(b, key("pop"), PopoverProps.make(anchor, true, CommandId.make(3u32)))
```

**Modal**

```chemical
let n = popover(b, key("pop"), PopoverProps.make(anchor, true, CommandId.make(4u32), OverlayPlacement.BottomStart, 6.0f, 260.0f, true))
```

## Tooltip

Hover/focus tooltip with deterministic delay, placement and max width.

| prop | type | required | default |
|---|---|---|---|
| `anchor` | `NodeId` | true | `` |
| `visible` | `bool` | true | `` |
| `text` | `string_view` | true | `` |
| `placement` | `OverlayPlacement` | false | `TopStart` |
| `gap` | `float` | false | `6` |
| `max_width` | `float` | false | `240` |
| `delay_ms` | `u32` | false | `500` |
| `shown_at_ms` | `double` | false | `0` |
| `test_id` | `string_view` | false | `` |

States: hidden, visible, hover, focus, dark, compact, text200

Examples:

**Tooltip**

```chemical
let n = tooltip(b, key("tip"), TooltipProps.make(anchor, true, "Tooltip content"))
```

**Delayed**

```chemical
let n = tooltip(b, key("tip"), TooltipProps.make(anchor, true, "Delayed", OverlayPlacement.TopStart, 6.0f, 220.0f, 500u32, 0.0))
```

## CommandPalette

Searchable command palette with groups, shortcuts, empty state and command dispatch.

| prop | type | required | default |
|---|---|---|---|
| `open` | `bool` | true | `` |
| `query` | `string_view` | true | `` |
| `commands` | `&[PaletteCommand]` | true | `` |
| `anchor` | `NodeId` | true | `` |
| `selected` | `u32` | false | `0` |
| `width` | `float` | false | `380` |
| `placement` | `OverlayPlacement` | false | `Center` |
| `test_id` | `string_view` | false | `` |

States: closed, open, query, empty, focus, selected, disabled, dark, compact, text200

Examples:

**Palette**

```chemical
let n = command_palette(b, key("palette"), CommandPaletteProps.make(true, "file", commands, anchor))
```

**Empty**

```chemical
let n = command_palette(b, key("palette"), CommandPaletteProps.make(true, "zzz", commands, anchor))
```

## Dialog

Modal dialog with title, description, scrollable body, actions and scrim.

| prop | type | required | default |
|---|---|---|---|
| `open` | `bool` | true | `` |
| `title` | `string_view` | true | `` |
| `description` | `string_view` | true | `` |
| `actions` | `&[DialogAction]` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `width` | `float` | false | `420` |
| `body_height` | `float` | false | `220` |
| `danger` | `bool` | false | `false` |
| `modal` | `bool` | false | `true` |
| `scrim` | `bool` | false | `true` |
| `test_id` | `string_view` | false | `` |

States: closed, open, focus, danger, modal, scrim, dark, compact, text200

Examples:

**Dialog**

```chemical
let d = dialog(b, key("dialog"), DialogProps.make(true, "Edit profile", "Update your details", actions, CommandId.make(1u32)))
```

**Danger**

```chemical
let d = confirm_dialog(b, key("confirm"), DialogProps.make(true, "Delete item", "Cannot be undone", actions, CommandId.make(2u32), 420.0f, 160.0f, true))
```

## AlertDialog

Alert dialog variant with a modal scrim and explicit actions.

| prop | type | required | default |
|---|---|---|---|
| `open` | `bool` | true | `` |
| `title` | `string_view` | true | `` |
| `description` | `string_view` | true | `` |
| `actions` | `&[DialogAction]` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `width` | `float` | false | `420` |
| `body_height` | `float` | false | `180` |
| `danger` | `bool` | false | `false` |
| `modal` | `bool` | false | `true` |
| `scrim` | `bool` | false | `true` |
| `test_id` | `string_view` | false | `` |

States: closed, open, focus, danger, modal, dark, compact, text200

Examples:

**Alert**

```chemical
let d = alert_dialog(b, key("alert"), DialogProps.make(true, "Heads up", "Something happened", actions, CommandId.make(3u32)))
```

## ConfirmDialog

Confirmation dialog with danger styling and explicit confirm/cancel actions.

| prop | type | required | default |
|---|---|---|---|
| `open` | `bool` | true | `` |
| `title` | `string_view` | true | `` |
| `description` | `string_view` | true | `` |
| `actions` | `&[DialogAction]` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `width` | `float` | false | `420` |
| `body_height` | `float` | false | `160` |
| `danger` | `bool` | false | `true` |
| `modal` | `bool` | false | `true` |
| `scrim` | `bool` | false | `true` |
| `test_id` | `string_view` | false | `` |

States: closed, open, focus, danger, modal, dark, compact, text200

Examples:

**Confirm**

```chemical
let d = confirm_dialog(b, key("confirm"), DialogProps.make(true, "Delete item", "Cannot be undone", actions, CommandId.make(4u32)))
```

## Sheet

Side or bottom sheet with size, scrim, modal focus trap and actions.

| prop | type | required | default |
|---|---|---|---|
| `open` | `bool` | true | `` |
| `side` | `SheetSide` | true | `` |
| `size` | `float` | true | `` |
| `title` | `string_view` | true | `` |
| `description` | `string_view` | true | `` |
| `actions` | `&[DialogAction]` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `body_height` | `float` | false | `240` |
| `modal` | `bool` | false | `true` |
| `scrim` | `bool` | false | `true` |
| `test_id` | `string_view` | false | `` |

States: closed, open, left, right, bottom, modal, dark, compact, text200

Examples:

**Sheet**

```chemical
let s = sheet(b, key("sheet"), SheetProps.make(true, SheetSide.Right, 240.0f, "Filters", "Choose filters", actions, CommandId.make(5u32)))
```

**Bottom**

```chemical
let s = sheet(b, key("sheet"), SheetProps.make(true, SheetSide.Bottom, 180.0f, "Details", "", actions, CommandId.make(6u32)))
```

## Toast

Single toast row with tone, body, action and close command.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `body` | `string_view` | true | `` |
| `tone` | `ToastTone` | true | `` |
| `action_label` | `string_view` | true | `` |
| `action_command` | `CommandId` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `duration_ms` | `u32` | false | `5000` |
| `shown_at_ms` | `double` | false | `0` |
| `paused` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: info, success, warning, danger, paused, dark, compact, text200

Examples:

**Toast**

```chemical
let t = toast(b, key("toast"), ToastData.make("Saved", "All changes saved", ToastTone.Success, "Undo", CommandId.make(7u32), CommandId.make(8u32)))
```

## ToastHost

Bounded toast stack with deterministic auto-dismiss metadata and live-region rows.

| prop | type | required | default |
|---|---|---|---|
| `toasts` | `&[ToastData]` | true | `` |
| `max_visible` | `u32` | false | `3` |
| `placement` | `OverlayPlacement` | false | `TopEnd` |
| `test_id` | `string_view` | false | `` |

States: empty, stack, limit, success, danger, dark, compact, text200

Examples:

**Stack**

```chemical
let t = toast_host(b, key("toasts"), ToastHostProps.make(toasts, 3u32))
```

## Scrim

Full-window scrim overlay used by modal surfaces.

| prop | type | required | default |
|---|---|---|---|
| `open` | `bool` | true | `` |

States: closed, open, dark, compact, text200

Examples:

**Scrim**

```chemical
let n = scrim(b, key("scrim"), true)
```

## Grid

Token-gap grid layout with fixed/fractional/auto tracks.

| prop | type | required | default |
|---|---|---|---|
| `columns` | `&[GridTrack]` | true | `` |
| `rows` | `&[GridTrack]` | true | `` |
| `gap` | `Space` | false | `SM` |
| `test_id` | `string_view` | false | `` |

States: default, compact, dark, text200

Examples:

**Grid**

```chemical
let n = layout_grid(b, key("grid"), GridProps.make(cols, rows))
```

## Wrap

Wrapping layout row with token gap and alignment.

| prop | type | required | default |
|---|---|---|---|
| `gap` | `Space` | false | `SM` |
| `align` | `Align` | false | `Start` |
| `test_id` | `string_view` | false | `` |

States: default, compact, dark, text200

Examples:

**Wrap**

```chemical
let n = layout_wrap(b, key("wrap"), WrapProps.make())
```

## SplitPane

Controlled two-pane split with keyboard/pointer ratio helper and minimum sizes.

| prop | type | required | default |
|---|---|---|---|
| `axis` | `SplitAxis` | true | `` |
| `ratio` | `float` | true | `` |
| `command` | `CommandId` | true | `` |
| `min_ratio` | `float` | false | `0.2` |
| `max_ratio` | `float` | false | `0.8` |
| `step` | `float` | false | `0.05` |
| `test_id` | `string_view` | false | `` |

States: horizontal, vertical, min, max, dark, compact, text200

Examples:

**Split**

```chemical
let s = split_pane(b, key("split"), SplitPaneProps.make(SplitAxis.Horizontal, 0.5f, CommandId.make(1u32)))
```

## Sidebar

Collapsible sectioned navigation with active/disabled items and keyboard navigation.

| prop | type | required | default |
|---|---|---|---|
| `collapsed` | `bool` | true | `` |
| `sections` | `&[SidebarSection]` | true | `` |
| `toggle_command` | `CommandId` | true | `` |
| `width` | `float` | false | `220` |
| `test_id` | `string_view` | false | `` |

States: expanded, collapsed, active, disabled, dark, compact, text200

Examples:

**Sidebar**

```chemical
let s = sidebar(b, key("sidebar"), SidebarProps.make(false, sections, CommandId.make(2u32)))
```

**Collapsed**

```chemical
let s = sidebar(b, key("sidebar"), SidebarProps.make(true, sections, CommandId.make(3u32)))
```

## Shell

Responsive page shell with header, nav, content, aside and footer slots.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `sidebar_collapsed` | `bool` | false | `false` |
| `show_aside` | `bool` | false | `true` |
| `test_id` | `string_view` | false | `` |

States: 640, 1024, 1440, dark, compact, text200

Examples:

**Shell**

```chemical
let s = shell(b, key("shell"), ShellProps.make("App"))
```

## Tabs

Controlled tabs with badges, wrap/overflow behavior and arrow/Home/End selection.

| prop | type | required | default |
|---|---|---|---|
| `selected` | `u32` | true | `` |
| `items` | `&[TabItem]` | true | `` |
| `test_id` | `string_view` | false | `` |

States: default, selected, disabled, badge, overflow, dark, compact, text200

Examples:

**Tabs**

```chemical
let n = tabs(b, key("tabs"), TabsProps.make(0u32, tabs_list))
```

## Navbar

Responsive top navigation with active/disabled links.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `items` | `&[NavItem]` | true | `` |
| `test_id` | `string_view` | false | `` |

States: 640, 1024, 1440, active, disabled, dark, compact, text200

Examples:

**Navbar**

```chemical
let n = navbar(b, key("nav"), NavbarProps.make("App", items))
```

## Breadcrumb

Breadcrumb trail with max-item truncation and ellipsis.

| prop | type | required | default |
|---|---|---|---|
| `items` | `&[Crumb]` | true | `` |
| `max_items` | `u32` | false | `4` |
| `test_id` | `string_view` | false | `` |

States: full, truncated, ellipsis, dark, compact, text200

Examples:

**Breadcrumb**

```chemical
let n = breadcrumb(b, key("crumbs"), BreadcrumbProps.make(items, 3u32))
```

## Pagination

Bounded page navigation with previous/next and numbered page commands.

| prop | type | required | default |
|---|---|---|---|
| `page` | `u32` | true | `` |
| `page_count` | `u32` | true | `` |
| `command_base` | `CommandId` | true | `` |
| `test_id` | `string_view` | false | `` |

States: first, middle, last, disabled, dark, compact, text200

Examples:

**Pagination**

```chemical
let n = pagination(b, key("pages"), PaginationProps.make(2u32, 20u32, CommandId.make(4u32)))
```

## Toolbar

Wrapping command toolbar with disabled actions.

| prop | type | required | default |
|---|---|---|---|
| `items` | `&[ToolbarItem]` | true | `` |
| `test_id` | `string_view` | false | `` |

States: default, disabled, wrap, dark, compact, text200

Examples:

**Toolbar**

```chemical
let n = toolbar(b, key("toolbar"), ToolbarProps.make(items))
```

## StatusBar

Compact status strip with live-region semantics.

| prop | type | required | default |
|---|---|---|---|
| `items` | `&[StatusItem]` | true | `` |
| `test_id` | `string_view` | false | `` |

States: default, dark, compact, text200

Examples:

**StatusBar**

```chemical
let n = status_bar(b, key("status"), StatusBarProps.make(items))
```

## VirtualList

Fixed or variable-height virtual list; only visible plus overscan items are built.

| prop | type | required | default |
|---|---|---|---|
| `row_height` | `float` | true | `` |
| `viewport_height` | `float` | true | `` |
| `offset_y` | `float` | true | `` |
| `selected` | `u32` | false | `0` |
| `overscan` | `u32` | false | `2` |
| `variable` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: fixed, variable, overscan, selected, 100k, dark, compact, text200

Examples:

**Virtual list**

```chemical
let n = virtual_list_view(b, key("list"), source, VirtualListProps.make(28.0f, 320.0f, offset))
```

## Table

Virtualized table with sticky header, columns, sort/filter source hooks, selection and horizontal/vertical scroll offsets.

| prop | type | required | default |
|---|---|---|---|
| `columns` | `&[DataColumn]` | true | `` |
| `row_height` | `float` | false | `32` |
| `header_height` | `float` | false | `32` |
| `viewport_height` | `float` | false | `320` |
| `offset_y` | `float` | false | `0` |
| `offset_x` | `float` | false | `0` |
| `selected` | `u32` | false | `0` |
| `overscan` | `u32` | false | `2` |
| `test_id` | `string_view` | false | `` |

States: 100k, sticky-header, scroll, sort, filter, selected, empty, loading, dark, compact, text200

Examples:

**Table**

```chemical
let n = table_view(b, key("table"), source, TableProps.make(columns))
```

## Tree

Virtualized flattened tree rows with expand/collapse source state and selection.

| prop | type | required | default |
|---|---|---|---|
| `row_height` | `float` | false | `28` |
| `viewport_height` | `float` | false | `320` |
| `offset_y` | `float` | false | `0` |
| `selected` | `u32` | false | `0` |
| `overscan` | `u32` | false | `2` |
| `test_id` | `string_view` | false | `` |

States: 10k, 100k, expanded, collapsed, selected, dark, compact, text200

Examples:

**Tree**

```chemical
let n = tree_view(b, key("tree"), source, TreeProps.make())
```

## Calendar

Month grid with weekday headers, selected/today/outside-month cells, min/max bounds and controlled keyboard navigation helpers.

| prop | type | required | default |
|---|---|---|---|
| `month` | `UiDate` | true | `` |
| `selected` | `UiDate` | true | `` |
| `today` | `UiDate` | true | `` |
| `min_date` | `UiDate` | true | `` |
| `max_date` | `UiDate` | true | `` |
| `command_base` | `CommandId` | true | `` |
| `prev_command` | `CommandId` | true | `` |
| `next_command` | `CommandId` | true | `` |
| `show_outside` | `bool` | false | `true` |
| `invalid` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: default, selected, today, outside-month, min, max, invalid, disabled, dark, compact, text200

Examples:

**Month**

```chemical
let n = calendar(b, key("cal"), CalendarProps.make(month, selected, today, min_date, max_date, CommandId.make(100u32), CommandId.make(200u32), CommandId.make(201u32)))
```

**Bounded**

```chemical
let n = calendar(b, key("cal"), CalendarProps.make(month, selected, today, min_date, max_date, CommandId.make(110u32), CommandId.make(210u32), CommandId.make(211u32), false, false, true))
```

## DatePicker

Controlled date field with an anchored calendar popover, ISO value and UTC-only civil date model.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `UiDate` | true | `` |
| `month` | `UiDate` | true | `` |
| `open` | `bool` | true | `` |
| `min_date` | `UiDate` | true | `` |
| `max_date` | `UiDate` | true | `` |
| `command_base` | `CommandId` | true | `` |
| `prev_command` | `CommandId` | true | `` |
| `next_command` | `CommandId` | true | `` |
| `open_command` | `CommandId` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `show_outside` | `bool` | false | `true` |
| `invalid` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: closed, open, selected, invalid, disabled, dark, compact, text200

Examples:

**Date**

```chemical
let n = date_picker(b, key("date"), DatePickerProps.make("Start date", value, month, true, min_date, max_date, CommandId.make(300u32), CommandId.make(400u32), CommandId.make(401u32), CommandId.make(402u32), CommandId.make(403u32)))
```

**Invalid**

```chemical
let n = date_picker(b, key("date"), DatePickerProps.make("Start date", value, month, false, min_date, max_date, CommandId.make(310u32), CommandId.make(410u32), CommandId.make(411u32), CommandId.make(412u32), CommandId.make(413u32), true, true, false))
```

## DateRangePicker

Controlled start/end range panel with order validation, preview hover and open/apply/cancel commands.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `start` | `UiDate` | true | `` |
| `end` | `UiDate` | true | `` |
| `hover` | `UiDate` | true | `` |
| `month` | `UiDate` | true | `` |
| `open` | `bool` | true | `` |
| `min_date` | `UiDate` | true | `` |
| `max_date` | `UiDate` | true | `` |
| `command_base` | `CommandId` | true | `` |
| `prev_command` | `CommandId` | true | `` |
| `next_command` | `CommandId` | true | `` |
| `open_command` | `CommandId` | true | `` |
| `apply_command` | `CommandId` | true | `` |
| `cancel_command` | `CommandId` | true | `` |
| `show_outside` | `bool` | false | `true` |
| `invalid` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: closed, open, start, end, in-range, hover-preview, invalid-order, disabled, dark, compact, text200

Examples:

**Range**

```chemical
let n = date_range_picker(b, key("range"), DateRangePickerProps.make("Date range", start, end, hover, month, true, min_date, max_date, CommandId.make(500u32), CommandId.make(600u32), CommandId.make(601u32), CommandId.make(602u32), CommandId.make(603u32), CommandId.make(604u32)))
```

**Invalid**

```chemical
let n = date_range_picker(b, key("range"), DateRangePickerProps.make("Date range", end, start, hover, month, true, min_date, max_date, CommandId.make(510u32), CommandId.make(610u32), CommandId.make(611u32), CommandId.make(612u32), CommandId.make(613u32), CommandId.make(614u32)))
```

## TimePicker

Controlled hour/minute picker with 12/24-hour display, minute step, fixed UTC offset and validation.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `UiTime` | true | `` |
| `format` | `TimeFormat` | true | `` |
| `minute_step` | `u8` | true | `` |
| `offset_minutes` | `i32` | true | `` |
| `open` | `bool` | true | `` |
| `command_base` | `CommandId` | true | `` |
| `open_command` | `CommandId` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `invalid` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: closed, open, h12, h24, utc, fixed-offset, invalid-step, disabled, dark, compact, text200

Examples:

**24-hour**

```chemical
let n = time_picker(b, key("time"), TimePickerProps.make("Start time", value, TimeFormat.H24, 15u8, 0i32, true, CommandId.make(700u32), CommandId.make(701u32), CommandId.make(702u32)))
```

**12-hour offset**

```chemical
let n = time_picker(b, key("time"), TimePickerProps.make("Start time", value, TimeFormat.H12, 30u8, 330i32, false, CommandId.make(710u32), CommandId.make(711u32), CommandId.make(712u32)))
```

## ColorPicker

Token swatches plus a controlled custom #RRGGBB/rgb() field with parse validation and command dispatch.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `selected_token` | `i32` | true | `` |
| `tokens` | `&[ColorToken]` | true | `` |
| `command_base` | `CommandId` | true | `` |
| `input` | `TextInputProps` | true | `` |
| `invalid` | `bool` | false | `false` |
| `disabled` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: token, custom, selected, invalid, disabled, dark, compact, text200

Examples:

**Tokens**

```chemical
let n = color_picker(b, key("color"), ColorPickerProps.make("Accent", "", 0i32, tokens, CommandId.make(800u32), input))
```

**Custom**

```chemical
let n = color_picker(b, key("color"), ColorPickerProps.make("Accent", "#1D4ED8", -1i32, tokens, CommandId.make(810u32), input, false, false))
```

## Alert

Inline alert with tone, variant, icon, action and dismiss command.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `action_command` | `CommandId` | true | `` |
| `close_command` | `CommandId` | true | `` |
| `body` | `string_view` | false | `` |
| `tone` | `FeedbackTone` | false | `Info` |
| `variant` | `FeedbackVariant` | false | `Soft` |
| `size` | `ControlSize` | false | `Md` |
| `icon` | `string_view` | false | `` |
| `action_label` | `string_view` | false | `` |
| `test_id` | `string_view` | false | `` |

States: info, success, warning, danger, soft, outline, action, dismiss, dark, compact, text200

Examples:

**Success**

```chemical
let n = alert(b, key("alert"), AlertProps.make("Saved", CommandId.make(1u32), CommandId.make(2u32), "All changes saved", FeedbackTone.Success, FeedbackVariant.Soft, ControlSize.Md, "✓", "Undo"))
```

**Danger**

```chemical
let n = alert(b, key("alert"), AlertProps.make("Failed", CommandId.make(3u32), CommandId.make(4u32), "Retry the request", FeedbackTone.Danger, FeedbackVariant.Outline, ControlSize.Sm, "!", "Retry"))
```

## Callout

Non-modal callout for contextual guidance with tone and variant.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `body` | `string_view` | false | `` |
| `tone` | `FeedbackTone` | false | `Neutral` |
| `variant` | `FeedbackVariant` | false | `Soft` |
| `size` | `ControlSize` | false | `Md` |
| `icon` | `string_view` | false | `` |
| `test_id` | `string_view` | false | `` |

States: neutral, info, success, warning, danger, soft, outline, dark, compact, text200

Examples:

**Info**

```chemical
let n = callout(b, key("callout"), CalloutProps.make("Tip", "Use keyboard shortcuts", FeedbackTone.Info))
```

**Warning**

```chemical
let n = callout(b, key("callout"), CalloutProps.make("Careful", "This cannot be undone", FeedbackTone.Warning, FeedbackVariant.Outline, ControlSize.Sm, "!"))
```

## ProgressBar

Determinate or indeterminate progress bar with value and busy semantics.

| prop | type | required | default |
|---|---|---|---|
| `value` | `float` | false | `0` |
| `max_value` | `float` | false | `100` |
| `indeterminate` | `bool` | false | `false` |
| `label` | `string_view` | false | `Progress` |
| `value_label` | `string_view` | false | `` |
| `show_value` | `bool` | false | `true` |
| `tone` | `FeedbackTone` | false | `Info` |
| `height` | `float` | false | `8` |
| `test_id` | `string_view` | false | `` |

States: determinate, indeterminate, zero, complete, dark, compact, text200

Examples:

**Determinate**

```chemical
let n = progress_bar(b, key("progress"), ProgressBarProps.make(40.0f, 100.0f, false, "Upload"))
```

**Indeterminate**

```chemical
let n = progress_bar(b, key("progress"), ProgressBarProps.make(0.0f, 100.0f, true, "Syncing", "", false))
```

## Spinner

Indeterminate loading spinner; rotation stops under reduced-motion.

| prop | type | required | default |
|---|---|---|---|
| `size` | `float` | false | `24` |
| `label` | `string_view` | false | `Loading` |
| `tone` | `FeedbackTone` | false | `Info` |
| `animated` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: animated, reduced-motion, dark, compact, text200

Examples:

**Loading**

```chemical
let n = spinner(b, key("spinner"), SpinnerProps.make(24.0f, "Loading"))
```

**Static**

```chemical
let n = spinner(b, key("spinner"), SpinnerProps.make(16.0f, "Syncing", FeedbackTone.Neutral, false))
```

## EmptyState

Centered empty-state card with icon, copy and optional action.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `action_command` | `CommandId` | true | `` |
| `body` | `string_view` | false | `` |
| `icon` | `string_view` | false | `○` |
| `action_label` | `string_view` | false | `` |
| `test_id` | `string_view` | false | `` |

States: empty, action, dark, compact, text200

Examples:

**Empty**

```chemical
let n = empty_state(b, key("empty"), EmptyStateProps.make("No results", CommandId.make(5u32), "Try another search", "○", "Reset"))
```

**No action**

```chemical
let n = empty_state(b, key("empty"), EmptyStateProps.make("No data", CommandId.make(0u32)))
```

## ErrorState

Error card with details and retry action; assertive live region.

| prop | type | required | default |
|---|---|---|---|
| `title` | `string_view` | true | `` |
| `retry_command` | `CommandId` | true | `` |
| `body` | `string_view` | false | `` |
| `details` | `string_view` | false | `` |
| `retry_label` | `string_view` | false | `Retry` |
| `test_id` | `string_view` | false | `` |

States: error, details, retry, dark, compact, text200

Examples:

**Error**

```chemical
let n = error_state(b, key("error"), ErrorStateProps.make("Request failed", CommandId.make(6u32), "Check your connection", "HTTP 503"))
```

**No retry**

```chemical
let n = error_state(b, key("error"), ErrorStateProps.make("Unavailable", CommandId.make(0u32), "Try again later"))
```

## Stat

Label/value/delta metric with semantic value and delta tone.

| prop | type | required | default |
|---|---|---|---|
| `label` | `string_view` | true | `` |
| `value` | `string_view` | true | `` |
| `delta` | `string_view` | false | `` |
| `delta_tone` | `StatDeltaTone` | false | `Neutral` |
| `size` | `ControlSize` | false | `Md` |
| `test_id` | `string_view` | false | `` |

States: neutral, positive, negative, sm, md, lg, dark, compact, text200

Examples:

**Revenue**

```chemical
let n = stat(b, key("stat"), StatProps.make("Revenue", "$42k", "+12%", StatDeltaTone.Positive))
```

**Negative**

```chemical
let n = stat(b, key("stat"), StatProps.make("Churn", "2.4%", "+0.3%", StatDeltaTone.Negative, ControlSize.Sm))
```

## Kbd

Keyboard shortcut keycap text.

| prop | type | required | default |
|---|---|---|---|
| `text` | `string_view` | true | `` |
| `test_id` | `string_view` | false | `` |

States: default, dark, compact, text200

Examples:

**Shortcut**

```chemical
let n = kbd(b, key("kbd"), KbdProps.make("Ctrl + K"))
```

**Escape**

```chemical
let n = kbd(b, key("kbd"), KbdProps.make("Esc"))
```

## StatusDot

Tone-colored status dot with optional label and pulse.

| prop | type | required | default |
|---|---|---|---|
| `tone` | `FeedbackTone` | true | `Neutral` |
| `label` | `string_view` | true | `` |
| `pulse` | `bool` | false | `false` |
| `test_id` | `string_view` | false | `` |

States: neutral, info, success, warning, danger, pulse, reduced-motion, dark, compact, text200

Examples:

**Online**

```chemical
let n = status_dot(b, key("dot"), StatusDotProps.make(FeedbackTone.Success, "Online"))
```

**Warning**

```chemical
let n = status_dot(b, key("dot"), StatusDotProps.make(FeedbackTone.Warning, "Degraded", true))
```
