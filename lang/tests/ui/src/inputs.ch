// P4.4 text input family tests: controlled values over the P2.4 edit core.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace text_input_tests {
func key_has_transform(b:&ViewBuilder,k:Key) : bool {
    switch(ui_internal::view_node_for_key(b,k)){Some(n)=>{return ui_internal::view_has_transform(b,n)}None()=>{}}
    return false
}
func ifail(name : *char) : bool { unsafe { printf("inputs FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true
}
func k_name() : Key { return key_of("name",1u64) }
func k_notes() : Key { return key_of("notes",2u64) }
func k_search() : Key { return key_of("search",3u64) }
func k_password() : Key { return key_of("password",4u64) }
func k_number() : Key { return key_of("number",5u64) }
func k_clear_name() : Key { return key_of("clear",k_name().id()) }
func k_clear_search() : Key { return key_of("clear",k_search().id()) }
func k_count_name() : Key { return key_of("count",k_name().id()) }
func name_props(app : &TextInputApp) : TextInputProps {
    return TextInputProps.make("Name",app.name.to_view(),CommandId.make(10u32),CommandId.make(11u32),CommandId.make(12u32),"Type your name","Hint text","","","",app.max_len,true,true,app.read_only,app.disabled,false,true,false,"")
}
func notes_props(app : &TextInputApp) : TextInputProps {
    return TextInputProps.make("Notes",app.notes.to_view(),CommandId.make(20u32),CommandId.make(21u32),CommandId.make(0u32),"Write notes","","","","",0u32,false,false,app.read_only,app.disabled,false,false,false,"")
}
func search_props(app : &TextInputApp) : TextInputProps {
    return TextInputProps.make("Search",app.search.to_view(),CommandId.make(0u32),CommandId.make(0u32),CommandId.make(30u32),"Search","","","","",0u32,false,true,app.read_only,app.disabled,false,false,false,"")
}
func password_props(app : &TextInputApp) : TextInputProps {
    return TextInputProps.make("Password",app.password.to_view(),CommandId.make(40u32),CommandId.make(0u32),CommandId.make(0u32),"Password","","","","",0u32,false,false,app.read_only,app.disabled,true,false,false,"")
}
func number_props(app : &TextInputApp) : NumberFieldProps {
    var p=TextInputProps.make("Count",app.number.to_view(),CommandId.make(50u32),CommandId.make(0u32),CommandId.make(0u32),"0","","","","",0u32,false,false,app.read_only,app.disabled,false,false,false,"")
    return NumberFieldProps.make(p,0.0f,100.0f,1.0f,false)
}
@direct_init
public struct TextInputApp {
    var name : string
    var notes : string
    var search : string
    var password : string
    var number : string
    var commands : u32
    var submits : u32
    var clears : u32
    var changes : u32
    var change_value : string
    var focus : u8
    var read_only : bool
    var disabled : bool
    var ime : bool
    var select : bool
    var max_len : u32
}
impl Application for TextInputApp {
    public func on_start(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(self.ime) {
            var r=ctx.begin_edit(text_input_edit_key(k_name()),"hello",false,false,32u32);if(r is Result.Err){return r}
            var p=ctx.ime(ImeTestEvent.Preedit("世界",1u32,0u32,Range{start:5u32,end:5u32}));if(p is Result.Err){return p}
            var c=ctx.ime(ImeTestEvent.Commit("世界",Range{start:5u32,end:5u32}));if(c is Result.Err){return c}
            var st=ctx.text_state(text_input_edit_key(k_name()));if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});self.name=string(v.text)}
        } else if(!self.disabled) {
            if(self.focus==1u8){var r=ctx.begin_edit(text_input_edit_key(k_name()),self.name.to_view(),false,self.read_only,self.max_len);if(r is Result.Err){return r}}
            else if(self.focus==2u8){var r=ctx.begin_edit(text_input_edit_key(k_notes()),self.notes.to_view(),false,self.read_only,0u32);if(r is Result.Err){return r}}
            else if(self.focus==3u8){var r=ctx.begin_edit(text_input_edit_key(k_search()),self.search.to_view(),false,self.read_only,0u32);if(r is Result.Err){return r}}
            else if(self.focus==4u8){var r=ctx.begin_edit(text_input_edit_key(k_password()),self.password.to_view(),true,self.read_only,0u32);if(r is Result.Err){return r}}
            else if(self.focus==5u8){var r=ctx.begin_edit(text_input_edit_key(k_number()),self.number.to_view(),false,self.read_only,0u32);if(r is Result.Err){return r}}
            if(self.focus==1u8 && self.select){ctx.set_selection(text_input_edit_key(k_name()),1u32,2u32)}
        }
        if(self.focus==1u8){ctx.focus(k_name())}
        else if(self.focus==2u8){ctx.focus(k_notes())}
        else if(self.focus==3u8){ctx.focus(k_search())}
        else if(self.focus==4u8){ctx.focus(k_password())}
        else if(self.focus==5u8){ctx.focus(k_number())}
        else if(self.focus==6u8){ctx.focus(k_clear_name())}
        else if(self.focus==7u8){ctx.focus(k_clear_search())}
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func view(&self, frame:&FrameInfo, b:&mut ViewBuilder) : Result<NodeId,UiError> {
        var root=ui_internal::view_root(b)
        b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var col=b.column(key("form"),Style.new().width(Dim.Fill()).height(Dim.Fill()).padding_all(Space.LG).gap(Space.SM));b.child(root,col)
        b.child(col,text_input(b,k_name(),name_props(self)))
        b.child(col,text_area(b,k_notes(),notes_props(self),3u32))
        b.child(col,search_field(b,k_search(),search_props(self)))
        b.child(col,password_field(b,k_password(),password_props(self)))
        b.child(col,number_field(b,k_number(),number_props(self)))
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self, ev:&UiEvent, ctx:&mut UiCtx) : Result<Unit,UiError> {
        if(ev.kind==EventKind.Focus) {
            if(ev.key.equals_key(k_name()) && !self.disabled){var _=ctx.begin_edit(text_input_edit_key(k_name()),self.name.to_view(),false,self.read_only,self.max_len)}
            else if(ev.key.equals_key(k_notes()) && !self.disabled){var _=ctx.begin_edit(text_input_edit_key(k_notes()),self.notes.to_view(),false,self.read_only,0u32)}
            else if(ev.key.equals_key(k_search()) && !self.disabled){var _=ctx.begin_edit(text_input_edit_key(k_search()),self.search.to_view(),false,self.read_only,0u32)}
            else if(ev.key.equals_key(k_password()) && !self.disabled){var _=ctx.begin_edit(text_input_edit_key(k_password()),self.password.to_view(),true,self.read_only,0u32)}
            else if(ev.key.equals_key(k_number()) && !self.disabled){var _=ctx.begin_edit(text_input_edit_key(k_number()),self.number.to_view(),false,self.read_only,0u32)}
        }
        if(ev.kind==EventKind.TextInput || ev.kind==EventKind.KeyDown) {
            var st=ctx.text_state(text_input_edit_key(k_name()));if(st is Option.Some){var Some(v)=st else return Result.Ok<Unit,UiError>(Unit{});if(!v.secure){self.name=string(v.text)}}
            var nt=ctx.text_state(text_input_edit_key(k_notes()));if(nt is Option.Some){var Some(v)=nt else return Result.Ok<Unit,UiError>(Unit{});if(!v.secure){self.notes=string(v.text)}}
            var sr=ctx.text_state(text_input_edit_key(k_search()));if(sr is Option.Some){var Some(v)=sr else return Result.Ok<Unit,UiError>(Unit{});if(!v.secure){self.search=string(v.text)}}
            var nm=ctx.text_state(text_input_edit_key(k_number()));if(nm is Option.Some){var Some(v)=nm else return Result.Ok<Unit,UiError>(Unit{});if(!v.secure){self.number=string(v.text)}}
        }
        if(ev.kind==EventKind.Command) {
            self.commands=self.commands+1u32
            switch(ev.payload){Command(p)=>{
                var id=p.id.raw()
                if(id==10u32||id==20u32){self.submits=self.submits+1u32}
                else if(id==11u32){
                    self.changes=self.changes+1u32
                    var cv_state=ctx.text_state(text_input_edit_key(k_name()))
                    if(cv_state is Option.Some){
                        var Some(cv)=cv_state else return Result.Ok<Unit,UiError>(Unit{})
                        self.change_value=string(cv.text)
                        self.name=string(cv.text)
                    }
                }
                else if(id==21u32){
                    self.changes=self.changes+1u32
                    var nv_state=ctx.text_state(text_input_edit_key(k_notes()))
                    if(nv_state is Option.Some){
                        var Some(nv)=nv_state else return Result.Ok<Unit,UiError>(Unit{})
                        self.notes=string(nv.text)
                    }
                }
                else if(id==12u32){self.name=string();var _=ctx.begin_edit(text_input_edit_key(k_name()),"",false,self.read_only,self.max_len);self.clears=self.clears+1u32}
                else if(id==30u32){self.search=string();var _=ctx.begin_edit(text_input_edit_key(k_search()),"",false,self.read_only,0u32);self.clears=self.clears+1u32}
            }default=>{}}
        }
        return Result.Ok<Unit,UiError>(Unit{})
    }
    public func paint(&self, frame:&FrameInfo, canvas:CanvasPaint, p:&mut Painter) : Result<Unit,UiError> { return Result.Ok<Unit,UiError>(Unit{}) }
    public func on_close(&mut self, frame:&FrameInfo, ctx:&mut UiCtx) : CloseAction { return CloseAction.Allow }
}
func base_app() : TextInputApp {
    return TextInputApp{name:string("abc"),notes:string("a\nb"),search:string("chem"),password:string("hunter2"),number:string("42"),commands:0u32,submits:0u32,clears:0u32,changes:0u32,change_value:string(""),focus:1u8,read_only:false,disabled:false,ime:false,select:false,max_len:8u32}
}
func opts() : Options {
    var o=Options.make();o.width=360;o.height=420;o.headless=true;o.fixed_time=true;o.max_frames=3u32;o.scale=1.0f;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";return o
}
func run_app(app:&mut TextInputApp) : bool {
    var r=run_headless(app,opts());return r is Result.Ok
}
func input_builder_checks() : bool {
    var b=ui_internal::new_view_builder(256u32,360.0f,420.0f);var root=ui_internal::view_root(&b)
    var p=TextInputProps.make("Name","abc",CommandId.make(10u32),CommandId.make(11u32),CommandId.make(12u32),"Type","Hint","","","",8u32,true,true,false,false,false,true,false,"")
    var n=text_input(&mut b,k_name(),p);b.child(root,n)
    var nf0=ui_internal::view_child_at(&b,n,1u32);var Some(nf0n)=nf0 else return ifail("input-field");var nc0=ui_internal::view_child_at(&b,nf0n,0u32);var Some(nc0n)=nc0 else return ifail("input-content-node");var nv0=ui_internal::view_child_at(&b,nc0n,0u32);var Some(nvn)=nv0 else return ifail("input-value-node")
    var tv=ui_internal::view_text(&b,nvn);var Some(t)=tv else return ifail("input-text");if(!same(t,"abc")){return ifail("input-value")}
    var cr0=ui_internal::view_child_at(&b,n,2u32);var Some(crn)=cr0 else return ifail("input-count-row");var cv0=ui_internal::view_child_at(&b,crn,0u32);var Some(cvn)=cv0 else return ifail("input-count-node");var cv=ui_internal::view_text(&b,cvn);var Some(c)=cv else return ifail("input-count-missing");if(!same(c,"3/8")){return ifail("input-count")}
    var sem=ui_internal::view_semantics(&b,nf0n);if(sem is Option.None){return ifail("input-sem")};var Some(s)=sem else return false
    if(s.role!=Role.TextField||!s.states.required||s.actions.set_value==false){return ifail("input-a11y")}
    var pw=password_field(&mut b,key_of("password",4u64),TextInputProps.make("Password","hunter2",CommandId.make(40u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,false,false,true,false,false,""));b.child(root,pw)
    var pfield=ui_internal::view_child_at(&b,pw,1u32);var Some(pfn)=pfield else return ifail("password-field");var pc0=ui_internal::view_child_at(&b,pfn,0u32);var Some(pc0n)=pc0 else return ifail("password-content-node");var pval=ui_internal::view_child_at(&b,pc0n,0u32);var Some(pvn)=pval else return ifail("password-value-node")
    var pv=ui_internal::view_text(&b,pvn);var Some(pt)=pv else return ifail("password-missing");if(same(pt,"hunter2")){return ifail("password-leak")};if(pt.size()!=21u){return ifail("password-mask")};var pi:size_t=0u;while(pi<pt.size()){var pc=unsafe(pt.data()[pi]) as u8;if(pc!=0xE2u8&&pc!=0x80u8&&pc!=0xA2u8){return ifail("password-mask-bullet")};pi=pi+1u}
    var ps=ui_internal::view_semantics(&b,pfn);var Some(pss)=ps else return ifail("password-sem");if(!pss.secure){return ifail("password-secure")}
    var nf=number_field(&mut b,k_number(),NumberFieldProps.make(TextInputProps.make("Count","abc",CommandId.make(50u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,false,false,false,false,false,""),0.0f,100.0f,1.0f,false));b.child(root,nf)
    var nff=ui_internal::view_child_at(&b,nf,1u32);var Some(nffn)=nff else return ifail("number-field");var nfv=ui_internal::view_child_at(&b,nffn,0u32);var Some(nfvn)=nfv else return ifail("number-value-node");var ns=ui_internal::view_semantics(&b,nffn);var Some(nss)=ns else return ifail("number-sem");if(!nss.states.invalid){return ifail("number-invalid")}
    if(number_clamp(-1.0f,0.0f,100.0f,5.0f)!=0.0f){return ifail("number-min")}
    if(number_clamp(42.0f,0.0f,100.0f,5.0f)!=40.0f){return ifail("number-step")}
    if(number_clamp(105.0f,0.0f,100.0f,5.0f)!=100.0f){return ifail("number-max")}
    // P10.1: a label-less search field uses its placeholder as the accessible
    // name and centers its value text with a transform rather than clipping.
    var sb=ui_internal::new_view_builder(128u32,280.0f,80.0f);var sroot=ui_internal::view_root(&sb)
    var sk=key_of("bare_search",21u64)
    var sp=TextInputProps.make("","",CommandId.make(0u32),CommandId.make(1u32),CommandId.make(2u32),"Search releases","","","","",0u32,false,false,false,false,false,false,false,"bare_search")
    var sn=search_field(&mut sb,sk,sp);sb.child(sroot,sn)
    var skn=ui_internal::view_node_for_key(&sb,sk);var Some(sknode)=skn else return ifail("bare-search-node")
    var sv=ui_internal::view_semantics(&sb,sknode);var Some(ssem)=sv else return ifail("bare-search-sem")
    if(ssem.role!=Role.SearchBox||!same(ssem.label,"Search releases")||!ssem.actions.focus||!ssem.actions.set_value){return ifail("bare-search-a11y")}
    var vk=text_input_edit_key(sk)
    // Baseline fix: no synthetic ascent lift transform is needed.
    if(key_has_transform(&sb,vk)){return ifail("bare-search-unexpected-lift")}
    if(ui_internal::view_node_for_key(&sb,key_of("clear",sk.id())) is Option.Some){return ifail("bare-search-clear-hidden")}
    // TextInputProps.text_override applies an explicit TextStyle to the value text.
    var obp=TextInputProps.make("Override","xy",CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"","","","","",0u32,false,false,false,false,false,false,false,"override-input")
    obp.text_override=TextStyle{family:FontFamily.Ui,family_name:string_view("Lato"),size:18.0f,weight:FontWeight.Bold,italic:false,line_height:1.2f,letter_spacing:0.0f,features:TextFeatures{ligatures:false,tabular_numbers:false,slashed_zero:false,stylistic_set:0u8,raw_tags:zeroed<[0]u32>()},tab_size:4u8}
    var on=text_input(&mut b,key_of("override_input",56u64),obp);b.child(root,on)
    var orow=ui_internal::view_child_at(&b,on,1u32);var Some(orown)=orow else return ifail("override-field")
    var ocontent=ui_internal::view_child_at(&b,orown,0u32);var Some(ocontentn)=ocontent else return ifail("override-content")
    var oval=ui_internal::view_child_at(&b,ocontentn,0u32);var Some(ovaln)=oval else return ifail("override-value")
    if((ui_internal::view_style_mask(&b,ovaln) & (1u64 << 32u64)) == 0u64){return ifail("text-override-style")}
    return true
}
func typing_checks() : bool {
    var app=base_app();headless_input_reset();headless_input_text("X");if(!run_app(&mut app)){return ifail("typing-run")};if(!same(app.name.to_view(),"abcX")){return ifail("typing-value")}
    var sel=base_app();sel.select=true;headless_input_reset();headless_input_text("X");if(!run_app(&mut sel)){return ifail("typing-run2")};if(!same(sel.name.to_view(),"aXc")){return ifail("typing-value2")}
    var back=base_app();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Backspace,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut back)){return ifail("back-run")};if(!same(back.name.to_view(),"ab")){return ifail("backspace")}
    var undo=base_app();headless_input_reset();headless_input_text("X");headless_input_key(EventKind.KeyDown,KeyCode.Z,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut undo)){return ifail("undo-run")};if(!same(undo.name.to_view(),"abc")){return ifail("undo")}
    var ime=base_app();ime.ime=true;headless_input_reset();if(!run_app(&mut ime)){return ifail("ime-run")};if(!same(ime.name.to_view(),"hello世界")){return ifail("ime-commit")}
    var clk=base_app();clk.focus=0u8;headless_input_reset();headless_input_pointer(EventKind.Press,60.0f,60.0f,1u8,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false});headless_input_pointer(EventKind.Release,60.0f,60.0f,1u8,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false});headless_input_text("Q");if(!run_app(&mut clk)){return ifail("click-run")};if(!same(clk.name.to_view(),"abcQ")){return ifail("click-focus")}
    return true
}
func submit_clear_checks() : bool {
    var sub=base_app();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut sub)){return ifail("submit-run")};if(sub.submits!=1u32||sub.commands!=1u32){return ifail("submit-count")}
    var ta=base_app();ta.focus=2u8;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut ta)){return ifail("ta-enter-run")};if(ta.submits!=0u32){return ifail("ta-enter-submit")}
    var tc=base_app();tc.focus=2u8;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Enter,Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut tc)){return ifail("ta-ctrl-run")};if(tc.submits!=1u32){return ifail("ta-ctrl-submit")}
    var clr=base_app();clr.focus=6u8;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Space,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut clr)){return ifail("clear-run")};if(clr.clears!=1u32||clr.name.size()!=0u){return ifail("clear-result")}
    var sclr=base_app();sclr.focus=7u8;headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Space,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut sclr)){return ifail("search-clear-run")};if(sclr.clears!=1u32||sclr.search.size()!=0u){return ifail("search-clear-result")}
    var dis=base_app();dis.disabled=true;headless_input_reset();headless_input_text("X");if(!run_app(&mut dis)){return ifail("disabled-run")};if(dis.name.size()!=3u){return ifail("disabled-change")}
    var ro=base_app();ro.read_only=true;headless_input_reset();headless_input_text("X");if(!run_app(&mut ro)){return ifail("readonly-run")};if(ro.name.size()!=3u){return ifail("readonly-change")}
    // UiHarness frames include the edit overlay (selection/caret) like the live host.
    var happ=base_app()
    var h_r=make_harness(&mut happ, opts())
    if(h_r is Result.Err){return ifail("harness-edit-new")}
    var Ok(h)=h_r else return false
    var s0=h.settle()
    if(s0 is Result.Err){h.close();return ifail("harness-edit-settle")}
    var c0=h.stats().commands
    var ctrl_a=Modifiers{shift:false,ctrl:true,alt:false,meta:false,caps:false}
    var kr=h.key(KeyCode.A,ctrl_a)
    var s1=h.settle()
    var c1=h.stats().commands
    h.close()
    if(kr is Result.Err || s1 is Result.Err){return ifail("harness-edit-key")}
    if(c1 <= c0){return ifail("harness-edit-selection")}
    return true
}
func change_command_checks() : bool {
    var one=base_app();headless_input_reset();headless_input_text("X");if(!run_app(&mut one)){return ifail("change-run")}
    if(one.changes!=1u32||one.commands!=1u32){return ifail("change-once")}
    if(!same(one.change_value.to_view(),"abcX")||!same(one.name.to_view(),"abcX")){return ifail("change-value")}

    var focus_only=base_app();headless_input_reset();if(!run_app(&mut focus_only)){return ifail("change-focus-run")}
    if(focus_only.changes!=0u32||focus_only.commands!=0u32){return ifail("change-focus-only")}

    var move=base_app();headless_input_reset();headless_input_key(EventKind.KeyDown,KeyCode.Left,Modifiers{shift:false,ctrl:false,alt:false,meta:false,caps:false},false,"");if(!run_app(&mut move)){return ifail("change-move-run")}
    if(move.changes!=0u32||!same(move.name.to_view(),"abc")){return ifail("change-unchanged-key")}

    var multi=base_app();headless_input_reset();headless_input_text("X");headless_input_text("Y");if(!run_app(&mut multi)){return ifail("change-multi-run")}
    if(multi.changes!=2u32||multi.commands!=2u32){return ifail("change-per-edit")}
    if(!same(multi.change_value.to_view(),"abcXY")||!same(multi.name.to_view(),"abcXY")){return ifail("change-multi-value")}

    var area=base_app();area.focus=2u8;headless_input_reset();headless_input_text("Z");if(!run_app(&mut area)){return ifail("change-area-run")}
    if(area.changes!=1u32||area.commands!=1u32){return ifail("change-area-once")}
    if(!same(area.notes.to_view(),"a\nbZ")){return ifail("change-area-value")}
    return true
}
func textarea_checks() : bool {
    var app=base_app();app.focus=2u8;headless_input_reset();headless_input_text("\nZ");if(!run_app(&mut app)){return ifail("textarea-run")};if(!same(app.notes.to_view(),"a\nb\nZ")){return ifail("textarea-newline")}
    var b=ui_internal::new_view_builder(64u32,360.0f,420.0f);var root=ui_internal::view_root(&b);var n=text_area(&mut b,k_notes(),notes_props(base_app()),3u32);b.child(root,n);var fld=ui_internal::view_child_at(&b,n,1u32);var Some(fldn)=fld else return ifail("textarea-field");var cn=ui_internal::view_child_at(&b,fldn,0u32);var Some(cnn)=cn else return ifail("textarea-content");var linesn=ui_internal::view_child_at(&b,cnn,0u32);var Some(linesnn)=linesn else return ifail("textarea-lines");var vn=ui_internal::view_child_at(&b,linesnn,0u32);var Some(vnn)=vn else return ifail("textarea-value-node");var t=ui_internal::view_text(&b,vnn);var Some(tv)=t else return ifail("textarea-missing");if(!same(tv,"a")){return ifail("textarea-text")}
    return true
}
func max_checks() : bool {
    var app=base_app();app.max_len=4u32;app.name=string("abcd");headless_input_reset();headless_input_text("XYZ");if(!run_app(&mut app)){return ifail("max-run")};if(app.name.size()!=4u){return ifail("max-len")}
    return true
}
public func run() : bool {
    if(!input_builder_checks()){return false}
    if(!typing_checks()){return false}
    if(!change_command_checks()){return false}
    if(!submit_clear_checks()){return false}
    if(!textarea_checks()){return false}
    if(!max_checks()){return false}
    return true
}
}
