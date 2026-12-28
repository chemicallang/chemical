# 4. Cookbook

Every recipe is adapted from a real app/library source in this repository; the
snippet is not a mock. Helper functions and imports are omitted for length — open
the linked source for the complete, compiling file. Run the matching test
command before copying a pattern into a new screen.

## 4.1 Form with validation and an error summary

Source: [`ui_settings/src/settings.ch`](../../../examples/ui_settings/src/settings.ch)
(`save`, `settings_field`, `form_error_summary`).

```chemical
// Validate in update, not view.
if(self.name.size()==0u){self.name_error=string("Name is required");ok=false}else{self.name_error=string()}
var at=string_view("@");var dot=string_view(".")
if(!ev.contains(&at) || !ev.contains(&dot)){self.email_error=string("Enter a valid email address");ok=false}else{self.email_error=string()}

// View: field composition carries label, hint, error, required marker.
settings_field(b,left,sk_name(),"Display name",app.name.to_view(),"Visible to teammates",app.name_error.to_view(),true,false)

// Summary lists each invalid field.
var errs=vector<FormError>()
if(app.name_error.size()>0u){errs.push(FormError.make("Display name",app.name_error.to_view(),CommandId.make(0u32)))}
if(app.email_error.size()>0u){errs.push(FormError.make("Email",app.email_error.to_view(),CommandId.make(0u32)))}
var summary=form_error_summary(b,key("profile_errors"),FormErrorSummaryProps.make(errs.as_span(),CommandId.make(0u32),"profile_errors"))
```

```bash
scripts/ui-test.sh --tcc --filter forms
scripts/ui-test.sh --tcc --filter settings
```

## 4.2 Virtualized table (100k rows, visible-only cells)

Source: [`ui_dashboard/src/dashboard.ch`](../../../examples/ui_dashboard/src/dashboard.ch)
(`ReleaseSource`, `table_card`). The row `Key` comes from the stable row id, not
the loop index.

```chemical
public struct ReleaseSource { var app:&DashboardApp }
impl TableSource for ReleaseSource {
    func count(&self) : size_t { return self.app.order.size() }
    func row_key(&self,index:size_t) : Key { return key_of("dash_release",self.app.order.at(index) as u64) }
    func row_extent(&self,index:size_t) : float { return 36.0f }
    func cell(&self,b:&mut ViewBuilder,row:size_t,column:string_view) : NodeId {
        var id=self.app.order.at(row)
        var cidx : u64 = 0u64
        if(column.equals_with_len("release",7u)){cidx=0u64}
        else if(column.equals_with_len("service",7u)){cidx=1u64}
        else if(column.equals_with_len("status",6u)){cidx=2u64}
        else{cidx=3u64}
        var text=string()
        // ... build the cell string for this column ...
        return b.text(key_of("dash_cell",(id as u64<<8u64)|cidx),text.to_view(),
            Style.new().width(Dim.Fill()).text(TextRole.Body).foreground(ColorToken.OnSurface))
    }
}

var cols=vector<DataColumn>()
cols.push(DataColumn.make("release","Release",Dim.Px(w0),TextAlign.Start,true,true))
cols.push(DataColumn.make("service","Service",Dim.Px(w1),TextAlign.Start,true,false))
var tp=TableProps.make(cols.as_span(),CommandId.make(CMD_TABLE_BASE),36.0f,32.0f,
    viewport,app.table_offset,0.0f,app.table_selected,3u32,SelectionMode.Single,
    app.sort_column_id(),app.table_sort_desc,"",false,false,"","dashboard_table")
var tv=table_view(b,key_of("table",key.id()),&src,tp)
b.child(c,tv)
```

```bash
scripts/ui-test.sh --tcc --filter table
scripts/ui-test.sh --llvm --filter dashboard
```

## 4.3 Dashboard charts (Canvas + real domain)

Source: [`ui_dashboard/src/dashboard.ch`](../../../examples/ui_dashboard/src/dashboard.ch)
(`make_line_chart`/`make_area_chart`/`make_bar_chart`, `chart_card`) and
[`../CHARTS-PATTERNS.md`](../CHARTS-PATTERNS.md).

```chemical
var c=Chart.make(ChartKind.Line,"Request volume",170.0f)
var pts=vector<ChartPoint>()
var i:u32=0u32
while(i<n){var y=1200.0f+f*(160.0f+(i*37u32%420u32) as float);pts.push(ChartPoint.make(i as float,y));i=i+1u32}
c.add_series(ChartSeries.make("Requests",pts,ColorToken.Chart1))
c.selection_command=CommandId.make(CMD_CHART_SELECT)
c.set_domain(0.0f,(n-1u32) as float,0.0f,50000.0f)
var node=chart_view(b,key_of("revenue_chart",1u64),&c)
b.child(parent,node)
```

Keep the domain stable across frames; provide a real loading/empty/error state;
do not claim GPU acceleration (v1 is CPU Canvas).

```bash
scripts/ui-test.sh --tcc --filter charts
scripts/ui-test.sh --tcc --filter dashboard
```

## 4.4 Chat message list + composer/IME path

Source: [`ui_chat/src/ui.ch`](../../../examples/ui_chat/src/ui.ch) (`message_list`,
composer panel).

```chemical
// Visible-only virtual list over 10k messages.
var src=MessageSource{app:app,width:pane_w}
var vp=app.viewport_for(b.frame_data.viewport.size.height,b.frame_data.viewport.size.width)
var list=virtual_list_view(b,key_of("messages",key.id()),&src,
    VirtualListProps.make(MESSAGE_ROW_H,vp,app.chat_offset,app.selected_message,0u32,false,"chat_messages"))

// Composer: controlled TextArea; Ctrl+Enter is handled in update.
var cp=input_props("",app.composer.to_view(),"","","",CommandId.make(CMD_SEND),
    CommandId.make(CMD_COMPOSER_CHANGE),CommandId.make(0u32),"chat_composer")
var ta=text_area(b,sk_composer(),cp,3u32)
var fld=ui_internal::view_child_at(b,ta,0u32)
if(fld is Option.Some){var Some(fn)=fld else return pane;b.semantics(fn,kit_sem(Role.MultilineTextField,"Message"))}
b.child(comp,ta)
```

The real native IME path is host-specific (GTK3 on Linux, Imm32/`WM_IME_*` on
Windows); headless IME is deterministic. A live system ibus/fcitx daemon and
live physical Windows IME candidate UI are not automated by the suite.

```bash
scripts/ui-test.sh --tcc --filter chat
scripts/ui-test.sh --tcc --filter ime
```

## 4.5 Media album grid, images, and CPU visualizer

Source: [`ui_media/src/ui.ch`](../../../examples/ui_media/src/ui.ch)
(`album_grid`, `paint_visualizer`, `visualizer_fallback`).

```chemical
var grid=b.wrap(mk(1101u64),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start))
var i:u8=0u8
while(i<ALBUM_TOTAL){
    var cp=cover_path(i)
    var card=b.column(mk(1200u64+i as u64),Style.new().width(Dim.Px(158.0f)).gap(Space.XS).padding_all(Space.XS).background(ColorToken.Surface).radius(Radius.MD))
    var img=b.image(mk(1300u64+i as u64),ImageSource.Path(cp.to_view()),
        Style.new().width(Dim.Px(142.0f)).height(Dim.Px(142.0f)).radius(Radius.MD).background(ColorToken.SurfaceSunken))
    b.semantics(img,kit_sem(Role.Image,album_name(i)))
    b.child(card,img)
    b.child(grid,card)
    i=i+1u8
}
b.child(c,grid)
```

The visualizer paints bars on `Canvas` (`paint_visualizer`) and uses a
token-styled bar row when compact/2× or reduced motion. It is CPU-only; no audio
is decoded or played.

```bash
scripts/ui-test.sh --tcc --filter media
CHEMICAL_UI_ASSETS_DEV=1 /tmp/ui_media_llvm
```

## 4.6 Dialogs, confirmation, and toasts

Sources: [`ui_settings/src/settings.ch`](../../../examples/ui_settings/src/settings.ch)
(confirm dialog), [`ui_chat/src/ui.ch`](../../../examples/ui_chat/src/ui.ch)
(toast host).

```chemical
if(self.danger_open){
    var acts=vector<DialogAction>()
    acts.push(DialogAction.make("Cancel",CommandId.make(CMD_CANCEL_DELETE),ButtonVariant.Ghost))
    acts.push(DialogAction.make("Delete account",CommandId.make(CMD_CONFIRM_DELETE),ButtonVariant.Danger))
    var d=confirm_dialog(b,key_of("settings_delete_dialog",36u64),
        DialogProps.make(true,"Delete account?","Local demo only. No remote account is modified.",
            acts.as_span(),CommandId.make(CMD_CANCEL_DELETE),440.0f,58.0f,true,true,true,"settings_delete_dialog"))
    b.child(root,d.root)
}

// Toasts are data rows; the app owns the timer/open state.
var toasts=vector<ToastData>()
toasts.push(ToastData.make(self.toast_text.to_view(),"Local demo only.",ToastTone.Success,
    "",CommandId.make(0u32),CommandId.make(CMD_TOAST_CLOSE),8000u32,frame.now_ms,false,"chat_toast"))
var th=toast_host(b,key("chat_toast_host"),ToastHostProps.make(toasts.as_span(),3u32,OverlayPlacement.TopEnd,"chat_toast_host"))
if(th.is_valid()){b.child(root,th)}
```

```bash
scripts/ui-test.sh --tcc --filter dialogs
scripts/ui-test.sh --tcc --filter overlays
```

## 4.7 Command palette and keyboard shortcuts

Source: [`ui_settings/src/settings.ch`](../../../examples/ui_settings/src/settings.ch)
(`open_palette`, `command_palette`).

```chemical
// Model state is opened by a typed command or Ctrl+K.
if(ev.modifiers.ctrl && ev.key_code==KeyCode.K){self.open_palette(ctx)}

// View: palette is anchored to a real NodeId; the app filters commands.
var pal=command_palette(b,sk_palette(),
    CommandPaletteProps.make(true,self.palette_query.to_view(),pcs.as_span(),root,
        0u32,420.0f,OverlayPlacement.Center,"settings_palette"))
if(pal.is_valid()){b.child(root,pal)}
```

```bash
scripts/ui-test.sh --tcc --filter overlays
scripts/ui-test.sh --tcc --filter settings
```

## 4.8 Pages/routing inside one window

The examples use one app model with a page index and a sidebar. This is a real
in-window route, not a URL router.

```chemical
// update
if(id==CMD_NAV_PROFILE){self.page=0u8}
else if(id==CMD_NAV_APPEARANCE){self.page=1u8}
else if(id==CMD_NAV_NOTIFICATIONS){self.page=2u8}
else if(id==CMD_NAV_SECURITY){self.page=3u8}

// view: sidebar owns active/disabled state; content switches on self.page
items.push(SidebarItem.make("Appearance",CommandId.make(CMD_NAV_APPEARANCE),self.page==1u8,false,0u32,"","settings_nav_appearance"))
```

For URL-backed pages in a web app, use the `web`/`page` libraries; this UI book
only covers the native app model.

```bash
scripts/ui-test.sh --tcc --filter navigation
scripts/ui-test.sh --tcc --filter settings
```

## 4.9 Themes, density, and 200% text

Source: [`ui_settings/src/settings.ch`](../../../examples/ui_settings/src/settings.ch)
(`theme`, `apply_theme`), [`../DESIGN.md`](../DESIGN.md),
[`../GUIDELINES.md`](../GUIDELINES.md).

```chemical
var t=Theme.light()
if(self.theme_mode==ThemeMode.Dark){t=Theme.dark()}
else if(self.theme_mode==ThemeMode.HighContrast){t=Theme.high_contrast()}
t.set_density(self.density)
t.set_text_scale(self.text_scale)
ctx.set_theme_mode(self.theme_mode)
ctx.set_theme(t)
ctx.set_text_scale(self.text_scale)
```

Test at least light + dark + compact; high-contrast and 200% where text-heavy.
The committed 200% screenshots are golden builds; **runtime headless text-scale
reflow is not exposed** (`FrameInfo.text_scale` propagation gap, P7.4). Do not
claim runtime 200% reflow from a 2× raster capture.

```bash
scripts/ui-test.sh --tcc --filter theme
scripts/ui-test.sh --tcc --filter settings_tour
```

## 4.10 Loading, empty, and error states

Source: [`ui_media/src/ui.ch`](../../../examples/ui_media/src/ui.ch)
(`state_view`), [`ui_patterns/src/patterns.ch`](../../../libs/ui_patterns/src/patterns.ch).

```chemical
if(app.data_state==STATE_LOADING){
    var sp=spinner(b,mk(1901u64),SpinnerProps.make(28.0f,"Loading library",FeedbackTone.Info,true))
    b.child(c,sp)
}else if(app.data_state==STATE_EMPTY || (app.data_state==STATE_READY && app.order.size()==0u)){
    var e=empty_state(b,mk(1906u64),EmptyStateProps.make("No tracks match",
        CommandId.make(0u32),"Clear the search to restore the local library.","○","","media_empty"))
    b.child(c,e)
}else{
    var e=error_state(b,mk(1909u64),ErrorStateProps.make("Library unavailable",
        CommandId.make(CMD_REFRESH),"The local demo library returned an error. No network request was made.","","Retry","media_error"))
    b.child(c,e)
}
```

State panels must have a real recovery command and live semantics; do not render
an empty chart/nav and call it an error state.

```bash
scripts/ui-test.sh --tcc --filter media
scripts/ui-test.sh --tcc --filter patterns
```

## 4.11 Test harness recipe (`ui_test`)

Source: [`lang/libs/ui_test`](../../../libs/ui_test/), [`../AGENT-TOOLS.md`](../AGENT-TOOLS.md) §2.

```chemical
var h_r = make_harness(&mut app, options())   // generic make_harness
if(h_r is Result.Err) { return }
var Ok(h) = h_r else return
var _ = h.settle()
var _ = h.frame()

var Some(n) = h.find_test_id("save") else return
var _ = h.click(n)
var _ = h.type_text("Ada")
var _ = h.assert_semantics(&ComponentSpec.make().with_role(Role.Button).with_name("Save"))
var _ = h.assert_no_overflow()
var rep = h.audit()                 // rep.errors / warnings / findings
var shot = h.screenshot("out.png")  // real PNG + FNV hash
```

```bash
scripts/ui-test.sh --tcc --filter uitest
scripts/ui-test.sh --llvm --filter uitest
```

## 4.12 Package and debug a real app

Packaging (Linux `.deb` + portable `.tar.gz`; Windows relocatable ZIP + `.cmd`
via `scripts/ui-bundle-windows.ps1`; no MSI/MSIX/AppImage):

```bash
scripts/ui-bundle-linux.sh --app settings
scripts/ui-bundle-test.sh --app settings
```

Live debug (native host: GTK3 on Linux, Win32 on Windows):

```bash
scripts/ui-cli.sh run /tmp/ui_settings_llvm
scripts/ui-cli.sh --pid <pid> tree --json
scripts/ui-cli.sh --pid <pid> audit --json   # exit 6 on real errors
scripts/ui-cli.sh --pid <pid> shot --out /tmp/settings.png
scripts/ui-cli.sh --pid <pid> capture start --path /tmp/settings-cap
scripts/ui-cli.sh --pid <pid> capture stop
scripts/ui-cli.sh --pid <pid> replay /tmp/settings-cap
scripts/ui-cli.sh --pid <pid> shutdown
```

On Windows use the PowerShell wrappers (`scripts/ui-cli-windows.ps1`,
`scripts/ui-probe-windows.ps1`) with LLVM-built UI binaries; see
[`../WINDOWS_HANDOFF.md`](../WINDOWS_HANDOFF.md). See
[`05-debugging.md`](05-debugging.md) for failure handling and
[`../BUNDLES.md`](../BUNDLES.md), [`../CLI.md`](../CLI.md) for the bundle and CLI
details.
