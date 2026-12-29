// P4.4b date/time/color picker tests: builders, semantics, commands,
// validation, keyboard helpers, layout bounds and deterministic goldens.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace pickers_tests {
func pfail(name : *char) : bool { unsafe { printf("pickers FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true
}
func D(y:i32,m:u8,d:u8) : UiDate { return UiDate.make(y,m,d) }
func unset_date() : UiDate { return UiDate.make(0i32,0u8,0u8) }
func T(h:u8,m:u8) : UiTime { return UiTime.make(h,m) }
func child(b:&ViewBuilder,n:NodeId,i:u32) : Option<NodeId> { return ui_internal::view_child_at(b,n,i) }
func sem_of(b:&ViewBuilder,n:NodeId) : Option<Semantics> { return ui_internal::view_semantics(b,n) }
func node_for(b:&ViewBuilder,k:Key) : Option<NodeId> { return ui_internal::view_node_for_key(b,k) }
func sem_key(b:&ViewBuilder,k:Key) : Option<Semantics> {
    var o=node_for(b,k);if(o is Option.None){return Option.None<Semantics>()};var Some(n)=o else return Option.None<Semantics>();return ui_internal::view_semantics(b,n)
}
func text_key(b:&ViewBuilder,k:Key) : Option<string_view> {
    var o=node_for(b,k);if(o is Option.None){return Option.None<string_view>()};var Some(n)=o else return Option.None<string_view>();return ui_internal::view_text(b,n)
}
func has_cmd_key(b:&ViewBuilder,k:Key) : bool {
    var o=node_for(b,k);if(o is Option.None){return false};var Some(n)=o else return false;return ui_internal::view_has_command(b,n)
}
func mods() : Modifiers { return Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false} }
func color_tokens() : vector<ColorToken> {
    var t=vector<ColorToken>();t.push(ColorToken.Primary);t.push(ColorToken.Success);t.push(ColorToken.Warning);t.push(ColorToken.Danger);return t
}
func color_input() : TextInputProps {
    return TextInputProps.make("", "#1D4ED8", CommandId.make(0u32), CommandId.make(9001u32), CommandId.make(0u32), "#1D4ED8", "", "", "", "", 32u32, false, false, false, false, false, false, false, "")
}
func color_input_blank() : TextInputProps {
    return TextInputProps.make("", "", CommandId.make(0u32), CommandId.make(9002u32), CommandId.make(0u32), "#RRGGBB", "", "", "", "", 32u32, false, false, false, false, false, false, false, "")
}
func calendar_props(month:UiDate,selected:UiDate,min_date:UiDate,max_date:UiDate,base:u32) : CalendarProps {
    return CalendarProps.make(month,selected,D(2026i32,12u8,4u8),min_date,max_date,CommandId.make(base),CommandId.make(base+1000u32),CommandId.make(base+1001u32),true,false,false,"")
}

func date_math_checks() : bool {
    if(!is_leap_year_civil(2024i32) || is_leap_year_civil(2026i32)){return pfail("leap")}
    if(month_days(2026i32,2u8)!=28u8 || month_days(2024i32,2u8)!=29u8){return pfail("feb")}
    if(month_days(2026i32,12u8)!=31u8 || month_days(2026i32,4u8)!=30u8){return pfail("months")}
    if(date_weekday(2026i32,12u8,4u8)!=5u8){return pfail("weekday")}
    if(!D(2026i32,2u8,28u8).add_days(1i32).equals_date(&D(2026i32,3u8,1u8))){return pfail("add-day")}
    if(!D(2026i32,12u8,31u8).add_days(1i32).equals_date(&D(2027i32,1u8,1u8))){return pfail("add-year")}
    if(!D(2026i32,1u8,31u8).add_months(1i32).equals_date(&D(2026i32,2u8,28u8))){return pfail("add-month-clamp")}
    if(!date_range_valid(&D(2026i32,11u8,1u8),&D(2026i32,11u8,30u8))){return pfail("range-valid")}
    if(date_range_valid(&D(2026i32,12u8,1u8),&D(2026i32,11u8,30u8))){return pfail("range-order")}
    if(calendar_index_for_date(D(2026i32,12u8,1u8),D(2026i32,12u8,4u8))!=5i32){return pfail("cell-index")}
    var c0=calendar_cell_date(D(2026i32,12u8,1u8),0u32)
    if(!c0.equals_date(&D(2026i32,11u8,29u8))){return pfail("cell-outside")}
    if(calendar_cell_in_month(D(2026i32,12u8,1u8),0u32)){return pfail("cell-outside-flag")}
    return true
}

func calendar_builder_checks() : bool {
    var b=ui_internal::new_view_builder(4096u32,520.0f,600.0f);var root=ui_internal::view_root(&b)
    var k=key_of("pickers_cal",1u64)
    var n=calendar(&mut b,k,calendar_props(D(2026i32,12u8,1u8),D(2026i32,12u8,4u8),unset_date(),unset_date(),5000u32));b.child(root,n)
    var s=sem_of(&b,n);var Some(cs)=s else return pfail("cal-sem")
    if(cs.role!=Role.Group||!same(cs.label,"Calendar")){return pfail("cal-a11y")}
    var title=text_key(&b,key_of("cal_title",k.id()));var Some(tt)=title else return pfail("cal-title")
    if(!same(tt,"Dec 2026")){return pfail("cal-title-value")}
    var d4k=calendar_day_key(k,5u32)
    var d4=text_key(&b,calendar_day_text_key(k,5u32));var Some(d4t)=d4 else return pfail("cal-day-text")
    if(!same(d4t,"4")){return pfail("cal-day-value")}
    if(!has_cmd_key(&b,d4k)){return pfail("cal-day-command")}
    var d4s=sem_key(&b,d4k);var Some(d4sv)=d4s else return pfail("cal-day-sem")
    if(!d4sv.states.selected||!same(d4sv.value,"2026-12-04")){return pfail("cal-day-selected")}
    var out=text_key(&b,calendar_day_text_key(k,0u32));var Some(outt)=out else return pfail("cal-out-text")
    if(!same(outt,"29")){return pfail("cal-out-value")}
    // min_date disables earlier cells.
    var b2=ui_internal::new_view_builder(512u32,520.0f,600.0f);var root2=ui_internal::view_root(&b2);var k2=key_of("pickers_cal_min",2u64)
    var n2=calendar(&mut b2,k2,calendar_props(D(2026i32,12u8,1u8),D(2026i32,12u8,4u8),D(2026i32,12u8,10u8),unset_date(),5200u32));b2.child(root2,n2)
    var d4k2=calendar_day_key(k2,5u32)
    if(has_cmd_key(&b2,d4k2)){return pfail("cal-min-command")}
    var d4s2=sem_key(&b2,d4k2);var Some(minv)=d4s2 else return pfail("cal-min-sem")
    if(!minv.states.disabled){return pfail("cal-min-disabled")}
    // Invalid month.
    var b3=ui_internal::new_view_builder(256u32,520.0f,260.0f);var root3=ui_internal::view_root(&b3);var k3=key_of("pickers_cal_bad",3u64)
    var n3=calendar(&mut b3,k3,calendar_props(D(2026i32,13u8,1u8),unset_date(),unset_date(),unset_date(),5400u32));b3.child(root3,n3)
    var bad=text_key(&b3,key_of("cal_error",k3.id()));if(bad is Option.None){return pfail("cal-invalid-text")}
    var bads=sem_of(&b3,n3);var Some(bv)=bads else return pfail("cal-invalid-sem")
    if(!bv.states.invalid){return pfail("cal-invalid-state")}
    if(ui_internal::view_diagnostic_count(&b)!=0u32||ui_internal::view_diagnostic_count(&b2)!=0u32||ui_internal::view_diagnostic_count(&b3)!=0u32){return pfail("cal-diag")}
    return true
}

func picker_builder_checks() : bool {
    var b=ui_internal::new_view_builder(4096u32,560.0f,900.0f);var root=ui_internal::view_root(&b)
    var dk=key_of("pickers_date",11u64)
    var dp=DatePickerProps.make("Start date",D(2026i32,12u8,4u8),D(2026i32,12u8,1u8),true,unset_date(),unset_date(),CommandId.make(6000u32),CommandId.make(7000u32),CommandId.make(7001u32),CommandId.make(7002u32),CommandId.make(7003u32),true,false,false,"pickers_date")
    var d=date_picker(&mut b,dk,dp);b.child(root,d)
    var ft=text_key(&b,key_of("picker_value",key_of("dp_field",dk.id()).id()));var Some(ftv)=ft else return pfail("dp-field-text")
    if(!same(ftv,"2026-12-04")){return pfail("dp-field-value")}
    var fs=sem_key(&b,key_of("dp_field",dk.id()));var Some(fsv)=fs else return pfail("dp-field-sem")
    if(fsv.role!=Role.Button||!fsv.has_popup){return pfail("dp-field-a11y")}
    var cs=sem_key(&b,key_of("dp_calendar",dk.id()));if(cs is Option.None){return pfail("dp-calendar")}
    // Range: valid and invalid order.
    var rk=key_of("pickers_range",12u64)
    var rp=DateRangePickerProps.make("Date range",D(2026i32,11u8,1u8),D(2026i32,11u8,30u8),D(2026i32,11u8,18u8),D(2026i32,11u8,1u8),true,unset_date(),unset_date(),CommandId.make(8000u32),CommandId.make(9000u32),CommandId.make(9001u32),CommandId.make(9002u32),CommandId.make(9003u32),CommandId.make(9004u32),true,false,false,"pickers_range")
    var r=date_range_picker(&mut b,rk,rp);b.child(root,r)
    var rt=text_key(&b,key_of("dr_value",rk.id()));var Some(rtv)=rt else return pfail("dr-value")
    if(!same(rtv,"2026-11-01 → 2026-11-30")){return pfail("dr-value-text")}
    var rs=sem_of(&b,r);var Some(rsv)=rs else return pfail("dr-sem")
    if(rsv.role!=Role.Group||rsv.states.invalid){return pfail("dr-a11y")}
    var applyk=key_of("dr_apply",(rk.id()<<8u64)|3u64);if(!has_cmd_key(&b,applyk)){return pfail("dr-apply-command")}
    var applys=sem_key(&b,applyk);var Some(aps)=applys else return pfail("dr-apply-sem")
    if(aps.states.disabled){return pfail("dr-apply-disabled")}
    // Invalid order shows a deterministic error and disables Apply.
    var b2=ui_internal::new_view_builder(4096u32,560.0f,900.0f);var root2=ui_internal::view_root(&b2);var rk2=key_of("pickers_range_bad",13u64)
    var rp2=DateRangePickerProps.make("Date range",D(2026i32,12u8,10u8),D(2026i32,12u8,1u8),unset_date(),D(2026i32,12u8,1u8),true,unset_date(),unset_date(),CommandId.make(8100u32),CommandId.make(9100u32),CommandId.make(9101u32),CommandId.make(9102u32),CommandId.make(9103u32),CommandId.make(9104u32),true,false,false,"")
    var r2=date_range_picker(&mut b2,rk2,rp2);b2.child(root2,r2)
    var err=text_key(&b2,key_of("dr_error",rk2.id()));if(err is Option.None){return pfail("dr-error-text")}
    var rs2=sem_of(&b2,r2);var Some(rsv2)=rs2 else return pfail("dr-bad-sem")
    if(!rsv2.states.invalid){return pfail("dr-bad-invalid")}
    var aps2=sem_key(&b2,key_of("dr_apply",(rk2.id()<<8u64)|3u64));var Some(ap2)=aps2 else return pfail("dr-bad-apply")
    if(!ap2.states.disabled){return pfail("dr-bad-apply-disabled")}
    if(ui_internal::view_diagnostic_count(&b)!=0u32||ui_internal::view_diagnostic_count(&b2)!=0u32){return pfail("picker-diag")}
    return true
}

func time_builder_checks() : bool {
    var h24=time_format(&T(14u8,30u8),TimeFormat.H24);if(!same(h24.to_view(),"14:30")){return pfail("time-h24")}
    var h12=time_format(&T(14u8,5u8),TimeFormat.H12);if(!same(h12.to_view(),"2:05 PM")){return pfail("time-h12")}
    var mid=time_format(&T(0u8,0u8),TimeFormat.H12);if(!same(mid.to_view(),"12:00 AM")){return pfail("time-midnight")}
    if(!time_is_valid(&T(14u8,30u8),15u8)){return pfail("time-valid")}
    if(time_is_valid(&T(14u8,31u8),15u8)){return pfail("time-step")}
    var off=time_offset_text(330i32);if(!same(off.to_view(),"UTC+05:30 (fixed offset)")){return pfail("time-offset")}
    var neg=time_offset_text(-300i32);if(!same(neg.to_view(),"UTC-05:00 (fixed offset)")){return pfail("time-offset-neg")}
    var b=ui_internal::new_view_builder(4096u32,560.0f,700.0f);var root=ui_internal::view_root(&b)
    var tk=key_of("pickers_time",21u64)
    var tp=TimePickerProps.make("Start time",T(14u8,30u8),TimeFormat.H24,15u8,330i32,true,CommandId.make(10000u32),CommandId.make(11000u32),CommandId.make(11001u32),false,false,"pickers_time")
    var n=time_picker(&mut b,tk,tp);b.child(root,n)
    var ft=text_key(&b,key_of("picker_value",key_of("tp_field",tk.id()).id()));var Some(ftv)=ft else return pfail("tp-field-text")
    if(!same(ftv,"14:30")){return pfail("tp-field-value")}
    var ot=text_key(&b,key_of("tp_offset",tk.id()));var Some(otv)=ot else return pfail("tp-offset-text")
    if(!same(otv,"UTC+05:30 (fixed offset)")){return pfail("tp-offset-value")}
    var hk=key_of("tp_hour",(tk.id()<<8u64)|14u64);var ht=text_key(&b,key_of("tp_cell_text",hk.id()));var Some(htv)=ht else return pfail("tp-hour-text")
    if(!same(htv,"14")){return pfail("tp-hour-value")}
    if(!has_cmd_key(&b,hk)){return pfail("tp-hour-command")}
    var mk=key_of("tp_minute",(tk.id()<<8u64)|2u64);var ms=sem_key(&b,mk);var Some(msv)=ms else return pfail("tp-minute-sem")
    if(!same(msv.label,"30")){unsafe{printf("tp-minute label '%s'\n",msv.label.data())};return pfail("tp-minute-value")}
    // Invalid step.
    var b2=ui_internal::new_view_builder(256u32,560.0f,300.0f);var root2=ui_internal::view_root(&b2);var tk2=key_of("pickers_time_bad",22u64)
    var tp2=TimePickerProps.make("Start time",T(14u8,31u8),TimeFormat.H12,15u8,0i32,false,CommandId.make(10100u32),CommandId.make(11100u32),CommandId.make(11101u32),false,false,"")
    var n2=time_picker(&mut b2,tk2,tp2);b2.child(root2,n2)
    var err=text_key(&b2,key_of("tp_error",tk2.id()));if(err is Option.None){return pfail("tp-error-text")}
    var s=sem_of(&b2,n2);var Some(sv)=s else return pfail("tp-sem");if(!sv.states.invalid){return pfail("tp-invalid")}
    if(ui_internal::view_diagnostic_count(&b)!=0u32||ui_internal::view_diagnostic_count(&b2)!=0u32){return pfail("time-diag")}
    return true
}

func color_checks() : bool {
    var short=color_parse_hex("#abc");var Some(sc)=short else return pfail("color-short")
    if(sc.r!=170u8||sc.g!=187u8||sc.b!=204u8){return pfail("color-short-value")}
    var rgb=color_parse_rgb("rgb(29, 78, 216)");var Some(rc)=rgb else return pfail("color-rgb")
    if(rc.r!=29u8||rc.g!=78u8||rc.b!=216u8){return pfail("color-rgb-value")}
    var hex=color_hex(&rc);if(!same(hex.to_view(),"#1D4ED8")){return pfail("color-hex")}
    if(color_is_valid("#GGGGGG")){return pfail("color-bad")}
    if(color_is_valid("rgb(300, 0, 0)")){return pfail("color-rgb-bad")}
    var rgbtext=color_rgb_text(&rc);if(!same(rgbtext.to_view(),"rgb(29, 78, 216)")){return pfail("color-rgb-text")}
    var tokens=color_tokens()
    var b=ui_internal::new_view_builder(4096u32,560.0f,500.0f);var root=ui_internal::view_root(&b)
    var ck=key_of("pickers_color",31u64)
    var cp=ColorPickerProps.make("Accent","#1D4ED8",-1i32,tokens.as_span(),CommandId.make(12000u32),color_input(),false,false,"pickers_color")
    var n=color_picker(&mut b,ck,cp);b.child(root,n)
    var sw0=key_of("cp_swatch",(ck.id()<<8u64)|0u64)
    if(!has_cmd_key(&b,sw0)){return pfail("color-swatch-command")}
    var sw0s=sem_key(&b,sw0);var Some(sws)=sw0s else return pfail("color-swatch-sem")
    if(sws.role!=Role.Button||sws.states.selected){return pfail("color-swatch-state")}
    var sem=sem_of(&b,n);var Some(csv)=sem else return pfail("color-sem")
    if(csv.role!=Role.Group||csv.states.invalid){return pfail("color-a11y")}
    // Custom token selection and invalid custom text.
    var b2=ui_internal::new_view_builder(4096u32,560.0f,500.0f);var root2=ui_internal::view_root(&b2);var ck2=key_of("pickers_color_bad",32u64)
    var cp2=ColorPickerProps.make("Accent","nope",0i32,tokens.as_span(),CommandId.make(12100u32),color_input(),false,false,"")
    var n2=color_picker(&mut b2,ck2,cp2);b2.child(root2,n2)
    var s2=sem_of(&b2,n2);var Some(v2)=s2 else return pfail("color-bad-sem");if(!v2.states.invalid){return pfail("color-bad-invalid")}
    var e2=text_key(&b2,key_of("cp_error",ck2.id()));if(e2 is Option.None){return pfail("color-bad-text")}
    var swsel=sem_key(&b2,key_of("cp_swatch",(ck2.id()<<8u64)|0u64));var Some(swv)=swsel else return pfail("color-selected")
    if(!swv.states.selected){return pfail("color-selected-state")}
    if(ui_internal::view_diagnostic_count(&b)!=0u32||ui_internal::view_diagnostic_count(&b2)!=0u32){return pfail("color-diag")}
    return true
}

func keyboard_checks() : bool {
    var d=D(2026i32,12u8,4u8)
    if(!calendar_key_date(d,KeyCode.Right).equals_date(&D(2026i32,12u8,5u8))){return pfail("key-right")}
    if(!calendar_key_date(d,KeyCode.Left).equals_date(&D(2026i32,12u8,3u8))){return pfail("key-left")}
    if(!calendar_key_date(d,KeyCode.Up).equals_date(&D(2026i32,11u8,27u8))){return pfail("key-up")}
    if(!calendar_key_date(d,KeyCode.Down).equals_date(&D(2026i32,12u8,11u8))){return pfail("key-down")}
    if(!calendar_key_date(d,KeyCode.Home).equals_date(&D(2026i32,11u8,29u8))){return pfail("key-home")}
    if(!calendar_key_date(d,KeyCode.End).equals_date(&D(2026i32,12u8,5u8))){return pfail("key-end")}
    if(!calendar_key_date(d,KeyCode.PageUp).equals_date(&D(2026i32,11u8,4u8))){return pfail("key-pgup")}
    if(!calendar_key_date(d,KeyCode.PageDown).equals_date(&D(2027i32,1u8,4u8))){return pfail("key-pgdn")}
    var clamped=calendar_key_date_clamped(D(2026i32,12u8,1u8),KeyCode.Left,D(2026i32,12u8,1u8),unset_date())
    if(!clamped.equals_date(&D(2026i32,12u8,1u8))){return pfail("key-clamp-min")}
    var app=CalendarApp{month:D(2026i32,12u8,1u8),selected:D(2026i32,12u8,4u8),commands:0u32}
    headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Right,mods(),false,"")
    var r=run_headless(&mut app,picker_options());if(r is Result.Err){return pfail("key-run")}
    if(!app.selected.equals_date(&D(2026i32,12u8,5u8))){return pfail("key-app-right")}
    headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.PageDown,mods(),false,"")
    var r2=run_headless(&mut app,picker_options());if(r2 is Result.Err){return pfail("key-run2")}
    if(!app.selected.equals_date(&D(2027i32,1u8,5u8))){return pfail("key-app-page")}
    if(app.month.month!=1u8||app.month.year!=2027i32){return pfail("key-app-month")}
    return true
}

func picker_options() : Options {
    var o=Options.make();o.width=640;o.height=760;o.headless=true;o.fixed_time=true;o.max_frames=3u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o
}

@direct_init
public struct CalendarApp {
    var month : UiDate
    var selected : UiDate
    var commands : u32
}
impl Application for CalendarApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> {
        var idx=calendar_index_for_date(self.month,self.selected)
        if(idx>=0i32){ctx.focus(calendar_day_key(key("pickers_cal_app"),idx as u32))}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var n=calendar(b,key("pickers_cal_app"),CalendarProps.make(self.month,self.selected,D(2026i32,12u8,4u8),unset_date(),unset_date(),CommandId.make(13000u32),CommandId.make(14000u32),CommandId.make(14001u32),true,false,false,"pickers_cal_app"))
        b.child(root,n);return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.KeyDown){
            var next=calendar_key_date(self.selected,ev.key_code)
            if(!next.equals_date(&self.selected)){
                self.selected=next;self.month=next.start_of_month()
                var idx=calendar_index_for_date(self.month,self.selected)
                if(idx>=0i32){ctx.focus(calendar_day_key(key("pickers_cal_app"),idx as u32))}
            }
        }
        if(ev.kind==EventKind.Command){switch(ev.payload){Command(p)=>{var id=p.id.raw();if(id>=13000u32&&id<13042u32){self.commands=self.commands+1u32;self.selected=calendar_cell_date(self.month,id-13000u32)}}default=>{}}}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}

func gallery_heading(b:&mut ViewBuilder,k:Key,text:string_view,level:u8,ts:float) : NodeId {
    var n=heading(b,k,HeadingProps.make(text,level))
    var h=34.0f;if(level<=1u8){h=54.0f}
    b.style(n,Style.new().height(Dim.Px(h*ts)))
    return n
}

// Deterministic gallery: a real dashboard range, a date/time pair and colour
// token/custom states.
@direct_init
public struct PickersGalleryApp { var compact : bool }
impl Application for PickersGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var ts=b.frame_data.text_scale;if(ts<=0.0f){ts=1.0f}
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var page=b.column(key("pickers_page"),Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.LG));b.child(root,page)
        var h=gallery_heading(b,key("pickers_title"),"Pickers",1u8,ts);b.child(page,h)
        var sub=b.text(key("pickers_sub"),"Calendar, date, range, time and colour pickers with controlled state.",Style.new().width(Dim.Fill()).text(TextRole.Caption).foreground(ColorToken.OnSurfaceMuted).wrap(WrapMode.Wrap));b.child(page,sub)
        var sec1=gallery_heading(b,key("pickers_range_title"),"Dashboard date range",3u8,ts);b.child(page,sec1)
        var rk=key("pickers_range")
        var rp=DateRangePickerProps.make("Reporting period",D(2026i32,11u8,1u8),D(2026i32,11u8,30u8),D(2026i32,11u8,18u8),D(2026i32,11u8,1u8),true,unset_date(),unset_date(),CommandId.make(20000u32),CommandId.make(21000u32),CommandId.make(21001u32),CommandId.make(21002u32),CommandId.make(21003u32),CommandId.make(21004u32),true,false,false,"pickers_range")
        var r=date_range_picker(b,rk,rp);b.child(page,r)
        var sec2=gallery_heading(b,key("pickers_dt_title"),"Date and time",3u8,ts);b.child(page,sec2)
        var dk=key("pickers_date")
        var tk=key("pickers_time")
        var wide=ts>1.5f
        var dp_open=true
        if(wide){dp_open=false}
        var dp=DatePickerProps.make("Start date",D(2026i32,12u8,4u8),D(2026i32,12u8,1u8),dp_open,unset_date(),unset_date(),CommandId.make(22000u32),CommandId.make(23000u32),CommandId.make(23001u32),CommandId.make(23002u32),CommandId.make(23003u32),true,false,false,"pickers_date")
        var tp=TimePickerProps.make("Start time",T(14u8,30u8),TimeFormat.H24,15u8,0i32,true,CommandId.make(24000u32),CommandId.make(25000u32),CommandId.make(25001u32),false,false,"pickers_time")
        if(wide){
            var col=b.column(key("pickers_dt_row"),Style.new().width(Dim.Fill()).gap(Space.SM).align_items(Align.Start));b.child(page,col)
            var col1=b.column(key("pickers_date_col"),Style.new().width(Dim.Fill()).gap(Space.XS));b.child(col,col1)
            b.child(col1,date_picker(b,dk,dp))
            var col2=b.column(key("pickers_time_col"),Style.new().width(Dim.Fill()).gap(Space.XS));b.child(col,col2)
            b.child(col2,time_picker(b,tk,tp))
            var spacer=b.row(key("pickers_overlay_space"),Style.new().width(Dim.Fill()).height(Dim.Px(360.0f * ts)));b.child(page,spacer)
        } else {
            var row=b.row(key("pickers_dt_row"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));b.child(page,row)
            var col1=b.column(key("pickers_date_col"),Style.new().width(Dim.Fill()).gap(Space.XS));b.child(row,col1)
            b.child(col1,date_picker(b,dk,dp))
            var col2=b.column(key("pickers_time_col"),Style.new().width(Dim.Fill()).gap(Space.XS));b.child(row,col2)
            b.child(col2,time_picker(b,tk,tp))
            var spacer=b.row(key("pickers_overlay_space"),Style.new().width(Dim.Fill()).height(Dim.Px(420.0f * ts)));b.child(page,spacer)
        }
        var sec3=gallery_heading(b,key("pickers_color_title"),"Accent colour",3u8,ts);b.child(page,sec3)
        var crow=b.column(key("pickers_color_row"),Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Start));b.child(page,crow)
        var tokens=color_tokens()
        var ck1=key("pickers_color_tokens")
        var cp1=ColorPickerProps.make("Token accent","",0i32,tokens.as_span(),CommandId.make(26000u32),color_input_blank(),false,false,"pickers_color_tokens")
        b.child(crow,color_picker(b,ck1,cp1))
        var ck2=key("pickers_color_custom")
        var cp2=ColorPickerProps.make("Custom accent","#1D4ED8",-1i32,tokens.as_span(),CommandId.make(27000u32),color_input(),false,false,"pickers_color_custom")
        b.child(crow,color_picker(b,ck2,cp2))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}


func near_center(a:Rect,b:Rect) : bool {
    var ca=a.x+a.w*0.5f;var cb=b.x+b.w*0.5f;var d=ca-cb;if(d<0.0f){d=0.0f-d};return d<=0.75f
}
func node_has_transform(b : &ViewBuilder, k : Key) : bool {
    switch(ui_internal::view_node_for_key(b,k)) { Some(n) => { return ui_internal::view_has_transform(b,n) } None() => {} }
    return false
}
func layout_center_checks() : bool {
    var b=ui_internal::new_view_builder(2048u32,420.0f,560.0f);var root=ui_internal::view_root(&b)
    var k=key_of("pickers_layout_cal",41u64)
    var n=calendar(&mut b,k,calendar_props(D(2026i32,12u8,1u8),D(2026i32,12u8,4u8),unset_date(),unset_date(),5000u32));b.child(root,n)
    var rk=key_of("pickers_layout_range",42u64)
    var rp=DateRangePickerProps.make("Date range",D(2026i32,11u8,1u8),D(2026i32,11u8,30u8),D(2026i32,11u8,18u8),D(2026i32,11u8,1u8),true,unset_date(),unset_date(),CommandId.make(8000u32),CommandId.make(9000u32),CommandId.make(9001u32),CommandId.make(9002u32),CommandId.make(9003u32),CommandId.make(9004u32),true,false,false,"")
    var r=date_range_picker(&mut b,rk,rp);b.child(root,r)
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("layout-font")}
    var lc=ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)),420.0f,560.0f)
    var ls=ui_internal::new_layout_state(2048u32)
    var _lr=ui_internal::layout_run(&mut ls,&b,&lc,&Theme.light());fs.close()
    // Calendar month title and weekday captions are centered in their rows.
    var oh=ui_internal::layout_rect_for_key(&ls,key_of("cal_header",k.id()));var Some(hdr)=oh else return pfail("layout-cal-header")
    var ot=ui_internal::layout_rect_for_key(&ls,key_of("cal_title",k.id()));var Some(title)=ot else return pfail("layout-cal-title")
    if(title.x<hdr.x-0.75f||title.x2()>hdr.x2()+0.75f){return pfail("layout-cal-title-bounds")}
    if(!near_center(title,hdr)){return pfail("layout-cal-title-center")}
    if(node_has_transform(&b,key_of("cal_title",k.id()))){return pfail("layout-cal-title-unexpected-lift")}
    var wi:u32=0u32;while(wi<7u32){
        var wk=key_of("cal_wd",(k.id()<<8u64)|(wi as u64));var wt=key_of("cal_wd_text",wk.id())
        var oc=ui_internal::layout_rect_for_key(&ls,wk);var Some(cell)=oc else return pfail("layout-cal-wd-cell")
        var ow=ui_internal::layout_rect_for_key(&ls,wt);var Some(wr)=ow else return pfail("layout-cal-wd-text")
        if(!near_center(wr,cell)){return pfail("layout-cal-wd-center")}
        if(node_has_transform(&b,wt)){return pfail("layout-cal-wd-unexpected-lift")}
        wi=wi+1u32
    }
    var dk=calendar_day_text_key(k,5u32)
    if(node_has_transform(&b,dk)){return pfail("layout-cal-day-unexpected-lift")}
    // Range picker month title sits centered between the previous/next buttons.
    var onav=ui_internal::layout_rect_for_key(&ls,key_of("dr_nav",rk.id()));var Some(nav)=onav else return pfail("layout-dr-nav")
    var om=ui_internal::layout_rect_for_key(&ls,key_of("dr_month",rk.id()));var Some(month)=om else return pfail("layout-dr-month")
    if(month.x<nav.x||month.x2()>nav.x2()||month.y<nav.y||month.y2()>nav.y2()){return pfail("layout-dr-month-bounds")}
    if(!near_center(month,nav)){return pfail("layout-dr-month-center")}
    if(node_has_transform(&b,key_of("dr_month",rk.id()))){return pfail("layout-dr-month-unexpected-lift")}
    var op=ui_internal::layout_rect_for_key(&ls,key_of("dr_prev",(rk.id()<<8u64)|4u64));var Some(prev)=op else return pfail("layout-dr-prev")
    var on=ui_internal::layout_rect_for_key(&ls,key_of("dr_next",(rk.id()<<8u64)|5u64));var Some(next)=on else return pfail("layout-dr-next")
    if(prev.x+prev.w>month.x+0.5f||next.x<month.x2()-0.5f){return pfail("layout-dr-nav-overlap")}
    return true
}

func expected_pickers_hash(name:string_view) : u64 {
    if(name.equals_with_len("pickers_light_1x.png",20u)){return 0xe3411f9a639fa543u64}
    if(name.equals_with_len("pickers_dark_1x.png",19u)){return 0x43e10d097a74de07u64}
    if(name.equals_with_len("pickers_light_compact_1x.png",28u)){return 0xb06c5c72029dfa45u64}
    if(name.equals_with_len("pickers_light_text200_1x.png",28u)){return 0xa58caa2ff41d7903u64}
    return 0u64
}
func render_pickers(name:string_view,dark:bool,compact:bool,scale:float,update:bool) : bool {
    var text200=name.contains(&string_view("text200"))
    ui_internal::style_store_reset();var o=Options.make();o.width=980;o.height=1720;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)};if(text200){o.font_size_scale=2.0f;o.height=3400;th.set_text_scale(2.0f)};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/pickers_gallery.png");var dir=string("lang/tests/ui/fixtures/pickers/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());var d=path::PathBuf.from("lang/tests/ui/fixtures/pickers/");var _=fs::create_dir_all(&d.as_path());if(update){out=expected}
    var app=PickersGalleryApp{compact:compact};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return pfail("pickers-shot")};var Ok(s)=shot else return false
    if(update){unsafe{printf("pickers %s hash=%llx\n",name.data(),s.hash)};return true}
    if(s.hash!=expected_pickers_hash(name)){unsafe{printf("pickers %s got=%llx\n",name.data(),s.hash)};return pfail("pickers-golden")}
    return true
}
func gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    if(!render_pickers("pickers_light_1x.png",false,false,1.0f,up)){return false}
    if(!render_pickers("pickers_dark_1x.png",true,false,1.0f,up)){return false}
    if(!render_pickers("pickers_light_compact_1x.png",false,true,1.0f,up)){return false}
    if(!render_pickers("pickers_light_text200_1x.png",false,false,1.0f,up)){return false}
    return true
}

func rect_contains(outer:Rect,inner:Rect) : bool {
    return inner.x >= outer.x - 0.5f && inner.y >= outer.y - 0.5f && inner.x + inner.w <= outer.x + outer.w + 0.5f && inner.y + inner.h <= outer.y + outer.h + 0.5f
}
func rect_overlap(a:Rect,b:Rect) : bool {
    if(a.x + a.w <= b.x + 0.5f || b.x + b.w <= a.x + 0.5f){return false}
    if(a.y + a.h <= b.y + 0.5f || b.y + b.h <= a.y + 0.5f){return false}
    return true
}
func rect_of(ls:&ui_internal::LayoutState,k:Key) : Option<Rect> { return ui_internal::layout_rect_for_key(ls,k) }
func inside(ls:&ui_internal::LayoutState,outer:Key,inner:Key,name:*char) : bool {
    var o=rect_of(ls,outer);var i=rect_of(ls,inner)
    if(o is Option.None||i is Option.None){return pfail(name)};var Some(or)=o else return false;var Some(ir)=i else return false
    if(!rect_contains(or,ir)){return pfail(name)};return true
}
func no_overlap(ls:&ui_internal::LayoutState,a:Key,b:Key,name:*char) : bool {
    var ao=rect_of(ls,a);var bo=rect_of(ls,b)
    if(ao is Option.None||bo is Option.None){return pfail(name)};var Some(ar)=ao else return false;var Some(br)=bo else return false
    if(rect_overlap(ar,br)){return pfail(name)};return true
}
func bounds_one(text_scale:float,compact:bool) : bool {
    ui_internal::style_store_reset()
    var w=980.0f;var h=1500.0f
    var o=Options.make();o.width=w as i32;o.height=h as i32;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_size_scale=text_scale
    var th=Theme.light();if(compact){th.set_density(Density.Compact)};if(text_scale>1.5f){th.set_text_scale(text_scale)}
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return pfail("bounds-font")}
    var b=ui_internal::new_view_builder(16384u32,w,h)
    var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)}
    b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp
    var app=PickersGalleryApp{compact:compact};var vr=app.view(&b.frame_data,&mut b);if(vr is Result.Err){return pfail("bounds-view")}
    var ls=ui_internal::new_layout_state(16384u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    var rk=key("pickers_range");var drcal=key_of("dr_cal",rk.id());var gridk=key_of("cal_grid",drcal.id())
    if(!inside(&ls,rk,gridk,"range-grid-inside")){return false}
    var drak=key_of("dr_actions",rk.id())
    if(!inside(&ls,rk,drak,"range-actions-inside")){return false}
    if(!inside(&ls,drak,key_of("dr_apply",(rk.id()<<8u64)|3u64),"range-apply-inside")){return false}
    if(!inside(&ls,drak,key_of("dr_cancel",(rk.id()<<8u64)|2u64),"range-cancel-inside")){return false}
    var i:u32=0u32
    while(i<42u32){
        var ck=calendar_day_key(drcal,i)
        if(!inside(&ls,gridk,ck,"range-cell-inside")){return false}
        if(i%7u32!=0u32){var prev=calendar_day_key(gridk,i-1u32);if(!no_overlap(&ls,prev,ck,"range-cell-overlap")){return false}}
        i=i+1u32
    }
    var dk=key("pickers_date");if(!inside(&ls,key("pickers_dt_row"),key_of("dp_field",dk.id()),"date-field-inside")){return false}
    var tk=key("pickers_time");if(!inside(&ls,key("pickers_dt_row"),key_of("tp_field",tk.id()),"time-field-inside")){return false}
    if(!inside(&ls,tk,key_of("tp_offset",tk.id()),"time-offset-inside")){return false}
    var ck1=key("pickers_color_tokens");if(!inside(&ls,key("pickers_color_row"),key_of("cp_swatches",ck1.id()),"color-swatches-inside")){return false}
    var ck2=key("pickers_color_custom");if(!inside(&ls,key("pickers_color_row"),key_of("cp_input",ck2.id()),"color-input-inside")){return false}
    fs.close();return true
}
func bounds_checks() : bool {
    if(!bounds_one(1.0f,false)){return false}
    if(!bounds_one(2.0f,false)){return false}
    if(!bounds_one(1.0f,true)){return false}
    if(!bounds_one(2.0f,true)){return false}
    return true
}
public func run() : bool {
    if(!date_math_checks()){return false}
    if(!calendar_builder_checks()){return false}
    if(!picker_builder_checks()){return false}
    if(!time_builder_checks()){return false}
    if(!color_checks()){return false}
    if(!keyboard_checks()){return false}
    if(!bounds_checks()){return false}
    if(!layout_center_checks()){return false}
    if(!gallery()){return false}
    return true
}
}
