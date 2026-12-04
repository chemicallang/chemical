# Chemical UI — page patterns and guidelines

**Status:** normative for P4.11 · **Date:** 2026-12-04
**Reference:** [`DESIGN.md`](DESIGN.md), [`API.md`](API.md), [`EXECUTION.md`](EXECUTION.md) P4.11.

Page patterns are **composition helpers**, not catalog components. They live in
`lang/libs/ui_patterns` and import `ui` + `ui_kit`; they never own application
state. Every pattern returns slot `NodeId`s (and command-backed actions) so an
app can fill it with its own data, commands and text.

```chemical
import ui
import ui_kit
import ui_patterns
```

The gallery images below are real deterministic headless renders from
`lang/tests/ui/src/patterns.ch` (light/dark/compact/200 % text). All 28 modes are
committed under [`patterns/`](patterns/); the test goldens are under
`lang/tests/ui/fixtures/patterns/`.

> **Density:** the compact render is produced by a `Density.Compact` theme, not
> by shrinking only the page margins. Text remains the same size; spacing,
> control padding and gaps use the compact token scale.

---

## 1. Hierarchy and page structure

Every page has **one** H1, a short description, and a clear primary action.

1. Use `ui_patterns::page_header` for the H1 + description + action row.
2. Put sections in cards/surfaces. Do not nest a card inside another card just
   for a border.
3. Use `Space.XXL` (or `pattern_gap`) between page sections, `Space.MD` between
   form rows, `Space.LG` for card padding.
4. Put the primary action last in the action row (right side in LTR).
5. At 200 % text the header stacks its actions below the title; content must
   reflow, not clip.

```chemical
var ph = ui_patterns::page_header(
    b, key("page_header"),
    PageHeaderProps.make("Overview", "Health, activity and the work that needs attention.")
)
var save = button(b, key("save"), ButtonProps.make("Save", CommandId.make(101u32), ButtonVariant.Primary))
b.child(ph.actions, save)
```

**Do:** one H1, one primary button, descriptive body copy.
**Don't:** two H1s, an action-only header with no context, or a title that relies
on colour to show state.

---

## 2. Spacing and density

Use tokens, never raw pixels:

| Use | Comfortable | Compact |
|---|---:|---:|
| icon gap | `Space.XS` (4) | 4 |
| tight padding | `Space.SM` (8) | 6 |
| form row / control gap | `Space.MD` (12) | 10 |
| card padding | `Space.LG` (16) | 14 |
| section gap | `Space.XXL` (32) | 28 |
| page padding | `Space.XL` (24) | 20 |

Rules:

- One density scale per screen. Do not mix comfortable and compact values.
- Compact changes spacing, not type size. Use the theme:
  `theme.set_density(Density.Compact)`.
- Prefer `page_header`, `form`, `card` and `table_view` so density is inherited.
- At 200 % text, scale fixed vertical boxes by `text_scale` (the kit components
  already do); do not hard-code a height that only fits 1×.

![Dashboard compact](patterns/dashboard_light_compact_1x.png)

---

## 3. Typography

Use `TextRole` through tokens; page titles use `TextRole.H1` exactly once.

| Role | Use |
|---|---|
| `H1` | page title |
| `H2` | page-level section or auth title |
| `H3` | card title |
| `H4` | form section / state title |
| `Body` | default copy, messages, table cells |
| `BodyStrong` | emphasis |
| `Label` | form label, button, tab |
| `Caption` | helper text, metadata, table headers |
| `Code` | code, inline key hints |

Body text wraps at `65ch` in prose; table cells target `≤75ch`. Links are
underlined, not colour-only. At 200 % text, titles and state bodies must reserve
enough line height and wrap; screenshots in this document are generated at that
scale.

---

## 4. Colour and state

Use `ColorToken` only. A status is never colour-only: pair the colour with an
icon, a text label, or role semantics.

- `Primary` = primary action / selected control.
- `Surface` = page; `SurfaceRaised` = cards; `SurfaceSunken` = wells/headers.
- `Danger` = destructive action and error state.
- `On*` tokens are the only colours used on filled tokens.
- Audit gates: body ≥4.5:1, large text ≥3:1, focus ring ≥3:1.

**Do:** “Error rate 0.12 %” with a red delta and label.
**Don't:** a red dot with no text, or a filled `Primary` surface with muted text.

---

## 5. Responsive rules

- **≥1440 px:** sidebar 220–240 px, three-column stat rows, page padding `XL`.
- **1024–1439 px:** sidebar 196–220 px, keep two/three columns if content fits.
- **640–1023 px:** shell collapses the sidebar to 52 px; use two-column stats.
- **<640 px:** one column; header/actions stack; tables scroll or become cards.
- **200 % text:** stack page-header actions, stack stat cards, scale table row
  and header heights, and let the page scroll vertically.
- **Split panes:** use `SplitPane` ratios in `0..1`; core keyboard/pointer
  resizing is supplied by the component.

---

## 6. Motion

- Use the motion tokens (`120/160/240/220 ms`); do not invent durations.
- Communicate state change, not decoration.
- Respect `reduced_motion`: skeletons, spinners, indeterminate progress, toasts
  and animated status dots stop moving; content remains visible.
- No continuous motion in an idle page.

---

## 7. Accessibility

Patterns compose components that already publish semantics; keep the roles.

| Pattern | Required semantics |
|---|---|
| Dashboard shell | `Navigation` sidebar, command-backed nav items, one page `Heading` |
| Settings | `Form`, `Group` sections, labelled `TextField`s, `Toolbar` action row |
| Auth | `Form`, labelled secure field, command-backed submit/secondary actions |
| Chat | `Navigation` channels, `List`/message stream, labelled composer |
| Master-detail | `Separator` resize handle with commands, list + detail headings |
| Data table | `Table`, `ColumnHeader`, `Row`, command-backed rows and toolbar |
| States | Loading `ProgressBar` + live status, Empty `Status`, Error `Alert` |

Keyboard requirements: Tab reaches every action; Enter/Space activates buttons;
the split divider is focusable and supports resize; the table rows and toolbar
items are reachable. Do not trap focus outside dialogs.

---

## 8. Pattern gallery

### 8.1 Dashboard shell

![Dashboard light](patterns/dashboard_light_1x.png)
![Dashboard dark](patterns/dashboard_dark_1x.png)
![Dashboard 200 % text](patterns/dashboard_light_text200_1x.png)

The shell supplies the sidebar, header, content slot and aside/footer. The app
fills content with a page header and sections.

```chemical
var nav = vector<SidebarItem>()
nav.push(SidebarItem.make("Overview", CommandId.make(201u32), true))
nav.push(SidebarItem.make("Activity", CommandId.make(202u32)))
var admin = vector<SidebarItem>()
admin.push(SidebarItem.make("Settings", CommandId.make(203u32)))
var sections = vector<SidebarSection>()
sections.push(SidebarSection.make("Workspace", nav.as_span()))
sections.push(SidebarSection.make("Admin", admin.as_span()))

var shell = ui_patterns::dashboard_shell(
    b, key("dashboard"),
    DashboardShellProps.make("Acme", sections.as_span(), CommandId.make(200u32), CommandId.make(204u32))
)
var header = ui_patterns::page_header(
    b, key_of("page_header", key("dashboard").id()),
    PageHeaderProps.make("Overview", "Health and the work that needs attention.")
)
b.child(shell.content, header.root)
// Fill header.actions, shell.content and shell.aside; use shell.nav only for
// custom chrome around the supplied sidebar.
```

### 8.2 Settings page

![Settings light](patterns/settings_light_1x.png)
![Settings dark](patterns/settings_dark_1x.png)
![Settings 200 % text](patterns/settings_light_text200_1x.png)

`settings_page` composes the shell, page header, `Form`, form sections and a
command-backed action row.

```chemical
var page = ui_patterns::settings_page(
    b, key("settings"),
    SettingsPageProps.make(
        "Settings", "Manage your workspace.",
        sections.as_span(), CommandId.make(300u32), CommandId.make(301u32),
        "Profile", "Public identity.", "Save changes", CommandId.make(310u32),
        "Discard", CommandId.make(311u32), ui_patterns::ready_state()
    )
)
var field = form_field(b, key("display_name"), FormFieldProps.make(
    TextInputProps.make("Display name", "Ada", CommandId.make(0u32), CommandId.make(312u32), CommandId.make(0u32)),
    false, true, false, 3u32
))
b.child(page.form_body, field.root)
```

### 8.3 Auth / login

![Auth light](patterns/auth_light_1x.png)
![Auth dark](patterns/auth_dark_1x.png)
![Auth 200 % text](patterns/auth_light_text200_1x.png)

Use `auth_page` for a centred card with a secure form and command-backed submit
and secondary actions.

```chemical
var auth = ui_patterns::auth_page(
    b, key("auth"),
    AuthPageProps.make(
        "Welcome back", "Sign in to continue.", "Sign in", "Use your email and password.",
        "Sign in", CommandId.make(400u32), "Create account", CommandId.make(401u32)
    )
)
var email = form_field(b, key("email"), FormFieldProps.make(
    TextInputProps.make("Email", "", CommandId.make(0u32), CommandId.make(402u32), CommandId.make(0u32)),
    false, true, false, 3u32
))
b.child(auth.body, email.root)
// auth.footer is a column for recovery/legal links.
```

### 8.4 Chat page

![Chat light](patterns/chat_light_1x.png)
![Chat dark](patterns/chat_dark_1x.png)
![Chat 200 % text](patterns/chat_light_text200_1x.png)

`chat_page` supplies channels in the sidebar, a message slot, a composer slot
and an optional details aside.

```chemical
var chat = ui_patterns::chat_page(
    b, key("chat"),
    ChatPageProps.make(
        "General", "Team conversation.", channel_sections.as_span(),
        CommandId.make(500u32), CommandId.make(501u32), ui_patterns::ready_state()
    )
)
// Fill chat.messages with message cards (use keyed rows, virtualise >100).
var input = text_input(b, key("composer"), TextInputProps.make(
    "", "", CommandId.make(0u32), CommandId.make(502u32), CommandId.make(0u32),
    "Message…"
))
b.child(chat.composer, input)
var send = button(b, key("send"), ButtonProps.make("Send", CommandId.make(503u32), ButtonVariant.Primary))
b.child(chat.composer, send)
```

For loading/empty/error, pass a non-ready `StatePanelProps`; the message and
composer slots are replaced by the state panel.

### 8.5 Master–detail

![Master–detail light](patterns/master_detail_light_1x.png)
![Master–detail dark](patterns/master_detail_dark_1x.png)
![Master–detail 200 % text](patterns/master_detail_light_text200_1x.png)

A resizable two-pane page. The list slot is intentionally generic: use
`virtual_list_view` for large lists.

```chemical
var page = ui_patterns::master_detail_page(
    b, key("workspaces"),
    MasterDetailPageProps.make(
        "Workspaces", "Choose a workspace.", ui_patterns::ready_state(),
        SplitAxis.Horizontal, 0.38f, CommandId.make(600u32),
        "Workspaces", "Workspace detail"
    )
)
var list = virtual_list_view(b, key("workspace_list"), &workspace_source,
    VirtualListProps.make(36.0f, 360.0f, 0.0f))
b.child(page.list_body, list)
// Fill page.detail_body with selected-item content and actions.
```

Scale `row_height`, viewport height and table column widths by `text_scale`
when the app supports 200 % text.

### 8.6 Data-table page

![Data table light](patterns/data_table_light_1x.png)
![Data table dark](patterns/data_table_dark_1x.png)
![Data table 200 % text](patterns/data_table_light_text200_1x.png)

The page supplies the header and a table slot. The app chooses its
`TableSource`; this keeps the helper non-generic and lets tables stay
monomorphised at the app boundary.

```chemical
var page = ui_patterns::data_table_page(
    b, key("table_page"),
    DataTablePageProps.make(
        "Workspaces", "All workspaces.", ui_patterns::ready_state(), toolbar.as_span()
    )
)
var table = table_view(b, key("workspaces_table"), &workspace_source,
    TableProps.make(columns.as_span(), CommandId.make(700u32), row_height, header_height, viewport_height))
b.child(page.table, table)
```

Pass `ui_patterns::StatePanelProps` for loading/empty/error; the table slot is
replaced by the state panel.

### 8.7 Empty, loading and error pages

![States light](patterns/states_light_1x.png)
![States dark](patterns/states_dark_1x.png)
![States 200 % text](patterns/states_light_text200_1x.png)

`state_page` is the full-page version; `state_panel` is the inline version for
cards. Both use the P4.10 feedback components.

```chemical
var empty = StatePanelProps.make(
    PageState.Empty, "No workspaces yet", "Create a workspace to start collaborating.",
    "New workspace", CommandId.make(800u32), "", CommandId.make(0u32)
)
var page = ui_patterns::state_page(
    b, key("empty_page"),
    StatePageProps.make("Workspaces", "Your workspaces.", empty)
)

var loading = StatePanelProps.make(
    PageState.Loading, "Loading workspaces", "Fetching the latest data.",
    "", CommandId.make(0u32), "", CommandId.make(0u32)
)
var inline = ui_patterns::state_panel(b, key("inline_state"), loading)
```

Ready states return an empty `content` slot; loading/empty/error states fill it
with a `ProgressBar`/`Status`/`Alert` panel and keep the page header.

---

## 9. Do / don't

| Do | Don't |
|---|---|
| Use `page_header` for one H1 and context | Put an H1 in every card |
| Use slot handles to keep state in the app | Hard-code demo data inside `ui_patterns` |
| Pass real commands to every action | Add a visual-only button with no command |
| Use `StatePanelProps` for loading/empty/error | Draw a spinner with no role/label |
| Scale row heights and columns for 200 % text | Clip table rows or titles |
| Use tokens for every colour/spacing/radius | Hard-code hex/rgb or pixel chrome |
| Use `virtual_list_view` above ~100 rows | Render a 10k-row list eagerly |
| Respect `reduced_motion` | Animate indefinitely on an idle page |

## 10. Known limits

- Patterns are composition only; they do not register catalog components.
- `data_table_page` exposes a `table` slot rather than taking a generic
  `TableSource`, so the app owns monomorphisation and `TableProps` scaling.
- The P4.11 gallery uses `form_field` for inputs; free-form controls go directly
  in a `FormSection`.
- Native GTK command routing remains pending (same P4.9/P4.10 limitation).
