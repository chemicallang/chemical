# Charts (`ui_charts` v1)

Charts are Canvas-backed and token-themed; there is no external chart library.
Use `chart_view(b, key, &chart)` inside a bounded container. Canvas painting is
CPU/raster; the accessibility fallback is a `Table`-shaped summary from
`chart_summary(chart)` when the app needs a non-visual path.

```chemical
using ui_charts;

var chart = Chart.make(ChartKind.Line, "Revenue", 220.0f)
chart.add_series(ChartSeries.make("This quarter", points, ColorToken.Chart1))
chart.set_domain(0.0f, 29.0f, 0.0f, 50000.0f)
chart.test_id = "revenue-chart"
var node = chart_view(b, key_of("revenue_chart", 1u64), &chart)
b.child(parent, node)
```

Kinds: `Line`, `Area`, `Bar`, `Scatter`, `Pie`, `Donut`, `Heatmap`.
States: `Ready`, `Loading`, `Empty`, `Error` (set `state` and `error_text`).
Bar mode: `Grouped`, `Stacked`. Series colors are `ColorToken.Chart1..N`.

Do:
- Keep the domain explicit (`set_domain`) so axes are stable across frames.
- Provide a title and `test_id`; keep data deterministic for goldens.
- Show a real loading/empty/error state instead of an empty chart.
- Provide a table/summary fallback for screen readers.

Don't:
- Do not use a chart for a single value; use `Stat`.
- Do not animate continuously under reduced motion.
- Do not claim GPU acceleration; v1 is CPU Canvas.

Test/golden: `scripts/ui-test.sh --tcc --filter charts`; real fixture
`lang/tests/ui/fixtures/kit/chart_light_1x.png` (also dark/compact variants).
Reference: `lang/libs/ui_charts/src/charts.ch`, `lang/docs/ui/GUIDELINES.md`.

---

# Page patterns (`ui_patterns` v1)

Patterns compose the kit into common page structures; they are not new visual
primitives. Use them to get consistent headers, state handling, and responsive
shells.

| Pattern | Use |
|---|---|
| `page_header` | Title, description, actions |
| `state_panel` / `state_page` | Ready / loading / empty / error with a recovery action |
| `dashboard_shell` | Sidebar + header + content + optional aside/footer |
| `settings_page` | Header + section nav + form body + actions |
| `auth_page` | Centered card + form body + footer |
| `chat_page` | Header + nav + message list + composer + aside |
| `master_detail_page` | Header + list/detail split |
| `data_table_page` | Header + toolbar + virtualized table + state |

```chemical
using ui_patterns;

var header = page_header(b, key_of("page_header", 1u64),
    PageHeaderProps.make("Projects", "All active projects"))
b.child(page, header.root)

var state = state_page(b, key_of("state_page", 2u64),
    StatePageProps.make("Projects", "All active projects",
        StatePanelProps.make(PageState.Empty, "No projects", "Create one",
            "New project", CommandId.make(1u32), "", CommandId.make(0u32))))
b.child(page, state.root)
```

Do:
- Use `state_page`/`state_panel` for loading, empty, and error so the recovery
  action and live semantics are consistent.
- Let patterns own structure; put your content in the returned handles.
- Keep one page header per page.

Don't:
- Do not duplicate pattern structure by hand; report a missing slot instead.
- Do not put app data mutation in `view`.

Test/golden: `scripts/ui-test.sh --tcc --filter patterns`; real fixtures
`lang/tests/ui/fixtures/patterns/{settings,dashboard,chat,auth,data_table,
master_detail,states}_{light,dark}_1x.png`. Reference:
`lang/libs/ui_patterns/src/patterns.ch`, `lang/docs/ui/GUIDELINES.md`.
