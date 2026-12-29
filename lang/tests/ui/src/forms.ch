// P4.9 forms, validation, labels and errors.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace forms_tests {
func ffail(name : *char) : bool { unsafe { printf("forms FAIL %s\n", name) }; return false }
func same(a:string_view,b:string_view) : bool {
    if(a.size()!=b.size()){return false}
    var i:size_t=0u;while(i<a.size()){if(unsafe(a.data()[i])!=unsafe(b.data()[i])){return false};i=i+1u};return true
}
func input_props(label:string_view,value:string_view,hint:string_view,error:string_view,required:bool,disabled:bool,read_only:bool,secure:bool,test_id:string_view) : TextInputProps {
    return TextInputProps.make(label,value,CommandId.make(0u32),CommandId.make(0u32),CommandId.make(0u32),"",hint,error,"","",0u32,false,false,read_only,disabled,secure,required,error.size()>0u,test_id)
}
func field(input:TextInputProps,optional:bool,autofocus:bool,multiline:bool,rows:u32,test_id:string_view) : FormFieldProps {
    return FormFieldProps.make(input,optional,autofocus,multiline,rows,test_id)
}
func field_root_key(k:Key) : Key { return key_of("input",k.hash()) }
func sem_of(b:&ViewBuilder,n:NodeId) : Option<Semantics> { return ui_internal::view_semantics(b,n) }
func child(b:&ViewBuilder,n:NodeId,i:u32) : Option<NodeId> { return ui_internal::view_child_at(b,n,i) }

func builder_checks() : bool {
    var b=ui_internal::new_view_builder(512u32,720.0f,1200.0f);var root=ui_internal::view_root(&b)
    var fk=key_of("forms_form",10u64)
    var f=form(&mut b,fk,FormProps.make("Account","Update your profile",true,false,false,"form_root"));b.child(root,f.root)
    var fsem=sem_of(&b,f.root);var Some(fs)=fsem else return ffail("form-sem")
    if(fs.role!=Role.Form || !same(fs.label,"Account") || !same(fs.description,"Update your profile")){return ffail("form-a11y")}
    var t0=child(&b,f.root,0u32);var Some(tn)=t0 else return ffail("form-title")
    var tv=ui_internal::view_text(&b,tn);var Some(tt)=tv else return ffail("form-title-text")
    if(!same(tt,"Account")){return ffail("form-title-value")}
    var d0=child(&b,f.root,1u32);var Some(dn)=d0 else return ffail("form-desc")
    var dv=ui_internal::view_text(&b,dn);var Some(dt)=dv else return ffail("form-desc-text")
    if(!same(dt,"Update your profile")){return ffail("form-desc-value")}
    var b0=child(&b,f.root,2u32);var Some(bn)=b0 else return ffail("form-body")
    if(bn.index()!=f.body.index()){return ffail("form-body-handle")}

    var sec=form_section(&mut b,key_of("forms_identity",11u64),FormSectionProps.make("Identity","Public profile fields"));b.child(f.body,sec)
    var ssem=sem_of(&b,sec);var Some(ss)=ssem else return ffail("section-sem")
    if(ss.role!=Role.Group || !same(ss.label,"Identity") || !same(ss.description,"Public profile fields")){return ffail("section-a11y")}

    var name_key=key_of("forms_name",1u64)
    var name_props=field(input_props("Display name","Ada","Visible to teammates","",true,false,false,false,"field_name"),false,true,false,3u32,"field_name")
    var name=form_field(&mut b,name_key,name_props);b.child(sec,name.root)
    var role_key=key_of("forms_role",2u64)
    var role=form_field(&mut b,role_key,field(input_props("Role","Engineer","Your primary role","",false,false,false,false,"field_role"),true,false,false,3u32,"field_role"));b.child(sec,role.root)
    var email_key=key_of("forms_email",3u64)
    var email=form_field(&mut b,email_key,field(input_props("Email","bad","","Enter a valid email",true,false,false,false,"field_email"),false,false,false,3u32,"field_email"));b.child(sec,email.root)
    var locked_key=key_of("forms_locked",4u64)
    var locked=form_field(&mut b,locked_key,field(input_props("Locked","Read only","","",false,true,false,false,"field_locked"),false,false,false,3u32,"field_locked"));b.child(sec,locked.root)
    var readonly_key=key_of("forms_readonly",5u64)
    var readonly=form_field(&mut b,readonly_key,field(input_props("Read only","Value","","",false,false,true,false,"field_readonly"),false,false,false,3u32,"field_readonly"));b.child(sec,readonly.root)

    // Required and optional indicators are visible label text.
    var nlabel=child(&b,name.root,0u32);var Some(nln)=nlabel else return ffail("name-label")
    var nlv=ui_internal::view_text(&b,nln);var Some(nlt)=nlv else return ffail("name-label-text")
    if(!same(nlt,"Display name *")){return ffail("required-marker")}
    var rlabel=child(&b,role.root,0u32);var Some(rln)=rlabel else return ffail("role-label")
    var rlv=ui_internal::view_text(&b,rln);var Some(rlt)=rlv else return ffail("role-label-text")
    if(!same(rlt,"Role (optional)")){return ffail("optional-marker")}
    var elabel=child(&b,email.root,0u32);var Some(eln)=elabel else return ffail("email-label")
    var elv=ui_internal::view_text(&b,eln);var Some(elt)=elv else return ffail("email-label-text")
    if(!same(elt,"Email *")){return ffail("email-required")}

    // The field row carries the role, the label/description relations and the
    // required/optional/invalid/disabled/read-only state.
    var nrow=child(&b,name.root,1u32);var Some(nrn)=nrow else return ffail("name-row")
    var nsem=sem_of(&b,nrn);var Some(ns)=nsem else return ffail("name-sem")
    if(ns.role!=Role.TextField || !ns.states.required || ns.states.invalid){return ffail("name-state")}
    if(ns.labelled_by is Option.None){return ffail("name-labelled-by")}
    if(ns.described_by is Option.None){return ffail("name-described-by")}
    var Some(lid)=ns.labelled_by else return ffail("name-labelled-unwrap")
    var Some(did)=ns.described_by else return ffail("name-described-unwrap")
    var h0=child(&b,name.root,2u32);var Some(hn)=h0 else return ffail("name-hint")
    if(lid.index()!=nln.index() || did.index()!=hn.index()){return ffail("name-relations")}
    var hv=ui_internal::view_text(&b,hn);var Some(ht)=hv else return ffail("name-hint-text")
    if(!same(ht,"Visible to teammates")){return ffail("name-hint-value")}

    var erow=child(&b,email.root,1u32);var Some(ern)=erow else return ffail("email-row")
    var esem=sem_of(&b,ern);var Some(es)=esem else return ffail("email-sem")
    if(!es.states.invalid || !same(es.error,"Enter a valid email")){return ffail("email-invalid")}
    if(es.described_by is Option.None){return ffail("email-described-by")}
    var Some(edid)=es.described_by else return ffail("email-described-unwrap")
    var eerr=child(&b,email.root,2u32);var Some(een)=eerr else return ffail("email-error-node")
    if(edid.index()!=een.index()){return ffail("email-error-relation")}
    var eet=ui_internal::view_text(&b,een);var Some(eetv)=eet else return ffail("email-error-text")
    if(!same(eetv,"Enter a valid email")){return ffail("email-error-value")}

    var lrow=child(&b,locked.root,1u32);var Some(lrn)=lrow else return ffail("locked-row")
    var lsem=sem_of(&b,lrn);var Some(ls)=lsem else return ffail("locked-sem")
    if(!ls.states.disabled){return ffail("locked-disabled")}
    var rrow=child(&b,readonly.root,1u32);var Some(rrn)=rrow else return ffail("readonly-row")
    var rsem=sem_of(&b,rrn);var Some(rs)=rsem else return ffail("readonly-sem")
    if(!rs.states.readonly){return ffail("readonly-state")}

    // Autofocus is intent: the handle names the row key for the app to focus.
    if(name.focus_key is Option.None){return ffail("autofocus-missing")}
    if(role.focus_key is Option.Some){return ffail("autofocus-extra")}
    if(!name.input_key.equals_key(name_key)){return ffail("input-key")}

    // Validation summary: Alert + one focusable row per field error.
    var errs=vector<FormError>();errs.push(FormError.make("Email","Enter a valid email",CommandId.make(9001u32)));errs.push(FormError.make("Name","Name is required",CommandId.make(0u32)))
    var sum=form_error_summary(&mut b,key_of("forms_summary",13u64),FormErrorSummaryProps.make(errs.as_span(),CommandId.make(9002u32),"Please fix the following errors","","form_summary"));if(!sum.is_valid()){return ffail("summary-invalid")};b.child(f.body,sum)
    var sumsem=sem_of(&b,sum);var Some(sms)=sumsem else return ffail("summary-sem")
    if(sms.role!=Role.Group || !same(sms.label,"Validation summary")){return ffail("summary-a11y")}
    var alert0=child(&b,sum,0u32);var Some(an)=alert0 else return ffail("summary-alert")
    var asem=sem_of(&b,an);var Some(av)=asem else return ffail("summary-alert-sem")
    if(av.role!=Role.Alert || av.states.live!=2u8){return ffail("summary-alert-a11y")}
    var list0=child(&b,sum,1u32);var Some(listn)=list0 else return ffail("summary-list")
    var row0=child(&b,listn,0u32);var Some(r0n)=row0 else return ffail("summary-row0")
    var row1=child(&b,listn,1u32);var Some(r1n)=row1 else return ffail("summary-row1")
    if(!ui_internal::view_has_command(&b,r0n)){return ffail("summary-command")}
    if(ui_internal::view_has_command(&b,r1n)){return ffail("summary-command-extra")}
    var st0=child(&b,r0n,1u32);var Some(stn)=st0 else return ffail("summary-text-node")
    var stv=ui_internal::view_text(&b,stn);var Some(stt)=stv else return ffail("summary-text")
    if(!same(stt,"Email: Enter a valid email")){return ffail("summary-text-value")}
    var empty_errs=vector<FormError>()
    var empty=form_error_summary(&mut b,key_of("forms_empty_summary",14u64),FormErrorSummaryProps.make(empty_errs.as_span(),CommandId.make(0u32)))
    if(empty.is_valid()){return ffail("summary-empty")}

    // Actions are real command-backed buttons, cancel before submit.
    var actions=form_actions(&mut b,key_of("forms_actions",12u64),FormActionsProps.make("Save",CommandId.make(9100u32),CommandId.make(9101u32),"Cancel",false,false,ButtonVariant.Primary,Justify.End,"form_actions"));b.child(f.body,actions)
    var cancel0=child(&b,actions,0u32);var Some(cn)=cancel0 else return ffail("actions-cancel")
    var submit0=child(&b,actions,1u32);var Some(sn)=submit0 else return ffail("actions-submit")
    if(!ui_internal::view_has_command(&b,cn) || !ui_internal::view_has_command(&b,sn)){return ffail("actions-commands")}
    var asem2=sem_of(&b,actions);var Some(asv)=asem2 else return ffail("actions-sem")
    if(asv.role!=Role.Toolbar){return ffail("actions-a11y")}

    if(ui_internal::view_diagnostic_count(&b)!=0u32){return ffail("form-diagnostics")}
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
    if(o is Option.None || i is Option.None){return ffail(name)};var Some(or)=o else return false;var Some(ir)=i else return false
    if(!rect_contains(or,ir)){return ffail(name)};return true
}
func no_overlap(ls:&ui_internal::LayoutState,a:Key,b:Key,name:*char) : bool {
    var ao=rect_of(ls,a);var bo=rect_of(ls,b)
    if(ao is Option.None || bo is Option.None){return ffail(name)};var Some(ar)=ao else return false;var Some(br)=bo else return false
    if(rect_overlap(ar,br)){return ffail(name)};return true
}
func min_h(ls:&ui_internal::LayoutState,k:Key,h:float,name:*char) : bool {
    var r=rect_of(ls,k);if(r is Option.None){return ffail(name)};var Some(rr)=r else return false;if(rr.h + 0.5f < h){return ffail(name)};return true
}
func bounds_one(text_scale:float,compact:bool) : bool {
    ui_internal::style_store_reset()
    var w=520.0f;var h=2400.0f
    var o=Options.make();o.width=w as i32;o.height=h as i32;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=1.0f;o.font_size_scale=text_scale
    var th=Theme.light();if(compact){th.set_density(Density.Compact)}
    var fs=ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs,"lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"))){return ffail("bounds-font")}
    var b=ui_internal::new_view_builder(1024u32,w,h)
    var vp=Viewport{size:Size.new(w,h),safe_area:Insets.zero(),breakpoint:headless_breakpoint(w)}
    b.frame_data=headless_make_frame(&o,vp,1.0f,0u64);b.viewport_data=vp
    var root=ui_internal::view_root(&b)
    var fk=key_of("bounds_form",1u64)
    var f=form(&mut b,fk,FormProps.make("Account","Update your profile"));b.child(root,f.root)
    var sec=form_section(&mut b,key_of("bounds_section",2u64),FormSectionProps.make("Identity","Public fields"));b.child(f.body,sec)
    var k1=key_of("bounds_name",11u64);var n1=form_field(&mut b,k1,field(input_props("Display name","Ada","Visible to teammates","",true,false,false,false,"bounds_name"),false,true,false,3u32,"bounds_name"));b.child(sec,n1.root)
    var k2=key_of("bounds_role",12u64);var n2=form_field(&mut b,k2,field(input_props("Role","Engineer","Your primary role","",false,false,false,false,"bounds_role"),true,false,false,3u32,"bounds_role"));b.child(sec,n2.root)
    var k3=key_of("bounds_email",13u64);var n3=form_field(&mut b,k3,field(input_props("Email","bad","","Enter a valid email",true,false,false,false,"bounds_email"),false,false,false,3u32,"bounds_email"));b.child(sec,n3.root)
    var k4=key_of("bounds_notes",14u64);var n4=form_field(&mut b,k4,field(input_props("Notes","Line one\nLine two","","",false,false,false,false,"bounds_notes"),false,false,true,3u32,"bounds_notes"));b.child(sec,n4.root)
    var errs=vector<FormError>();errs.push(FormError.make("Email","Enter a valid email",CommandId.make(9201u32)))
    var summary_key=key_of("bounds_summary",3u64);var sum=form_error_summary(&mut b,summary_key,FormErrorSummaryProps.make(errs.as_span(),CommandId.make(0u32)));if(sum.is_valid()){b.child(f.body,sum)}
    var actions_key=key_of("bounds_actions",4u64);var acts=form_actions(&mut b,actions_key,FormActionsProps.make("Save",CommandId.make(9202u32),CommandId.make(9203u32),"Cancel",false,false,ButtonVariant.Primary,Justify.End,"bounds_actions"));b.child(f.body,acts)
    var ls=ui_internal::new_layout_state(1024u32);var tc=unsafe(ui_internal::text_context_from_set(&raw mut fs));var lc=ui_internal::new_layout_context(tc,w,h);var _=ui_internal::layout_run(&mut ls,&b,&lc,&th)
    if(!inside(&ls,fk,key_of("title",fk.id()),"form-title-inside")){return false}
    if(!inside(&ls,fk,key_of("desc",fk.id()),"form-desc-inside")){return false}
    if(!inside(&ls,fk,key_of("body",fk.id()),"form-body-inside")){return false}
    if(!inside(&ls,fk,key_of("input",k1.hash()),"field1-inside")){return false}
    if(!inside(&ls,fk,key_of("input",k2.hash()),"field2-inside")){return false}
    if(!inside(&ls,fk,key_of("input",k3.hash()),"field3-inside")){return false}
    if(!inside(&ls,fk,key_of("input",k4.hash()),"field4-inside")){return false}
    if(!no_overlap(&ls,key_of("input",k1.hash()),key_of("input",k2.hash()),"field1-field2-overlap")){return false}
    if(!no_overlap(&ls,key_of("input",k2.hash()),key_of("input",k3.hash()),"field2-field3-overlap")){return false}
    if(!no_overlap(&ls,key_of("input",k3.hash()),key_of("input",k4.hash()),"field3-field4-overlap")){return false}
    if(!inside(&ls,key_of("input",k1.hash()),key_of("label",k1.id()),"field1-label-inside")){return false}
    if(!inside(&ls,key_of("input",k1.hash()),k1,"field1-control-inside")){return false}
    if(!inside(&ls,key_of("input",k1.hash()),key_of("hint",k1.id()),"field1-hint-inside")){return false}
    if(!no_overlap(&ls,key_of("label",k1.id()),k1,"field1-label-control-overlap")){return false}
    if(!no_overlap(&ls,k1,key_of("hint",k1.id()),"field1-control-hint-overlap")){return false}
    if(!inside(&ls,key_of("input",k3.hash()),key_of("error",k3.id()),"field3-error-inside")){return false}
    if(!no_overlap(&ls,k3,key_of("error",k3.id()),"field3-control-error-overlap")){return false}
    if(!min_h(&ls,key_of("label",k1.id()),18.0f*text_scale,"field1-label-height")){return false}
    if(!min_h(&ls,k1,34.0f*text_scale,"field1-control-height")){return false}
    if(!inside(&ls,fk,summary_key,"summary-inside")){return false}
    if(!inside(&ls,fk,actions_key,"actions-inside")){return false}
    if(!no_overlap(&ls,summary_key,actions_key,"summary-actions-overlap")){return false}
    var cancel=key_of("cancel",(actions_key.id()<<1u64)|0u64);var submit=key_of("submit",(actions_key.id()<<1u64)|1u64)
    if(!inside(&ls,actions_key,cancel,"actions-cancel-inside")){return false}
    if(!inside(&ls,actions_key,submit,"actions-submit-inside")){return false}
    if(!no_overlap(&ls,cancel,submit,"actions-cancel-submit-overlap")){return false}
    fs.close();return true
}
func bounds_checks() : bool {
    if(!bounds_one(1.0f,false)){return false}
    if(!bounds_one(2.0f,false)){return false}
    if(!bounds_one(1.0f,true)){return false}
    if(!bounds_one(2.0f,true)){return false}
    return true
}

@direct_init
public struct FormsGalleryApp { var compact:bool }
impl Application for FormsGalleryApp {
    public func on_start(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func view(&self,frame:&FrameInfo,b:&mut ViewBuilder):Result<NodeId,UiError>{
        var root=ui_internal::view_root(b);b.style(root,Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var pad=Space.LG;var gap=Space.MD;if(self.compact){pad=Space.MD;gap=Space.SM}
        var page=b.column(key("forms_gallery"),Style.new().width(Dim.Fill()).padding_all(pad).gap(gap));b.child(root,page)
        var f=form(b,key_of("gallery_form",1u64),FormProps.make("Account settings","Required fields are marked with an asterisk."));b.child(page,f.root)
        var identity=form_section(b,key_of("gallery_identity",2u64),FormSectionProps.make("Identity","Public profile fields"));b.child(f.body,identity)
        var n=form_field(b,key_of("gallery_name",21u64),field(input_props("Display name","Ada Lovelace","Visible to teammates","",true,false,false,false,"gallery_name"),false,true,false,3u32,"gallery_name"));b.child(identity,n.root)
        var e=form_field(b,key_of("gallery_email",22u64),field(input_props("Email","ada@example","","Enter a valid email",true,false,false,false,"gallery_email"),false,false,false,3u32,"gallery_email"));b.child(identity,e.root)
        var prefs=form_section(b,key_of("gallery_prefs",3u64),FormSectionProps.make("Preferences","Optional and locked fields"));b.child(f.body,prefs)
        var role=form_field(b,key_of("gallery_role",23u64),field(input_props("Role","Engineer","Your primary role","",false,false,false,false,"gallery_role"),true,false,false,3u32,"gallery_role"));b.child(prefs,role.root)
        var ro=form_field(b,key_of("gallery_readonly",24u64),field(input_props("Workspace","chemical","","",false,false,true,false,"gallery_readonly"),false,false,false,3u32,"gallery_readonly"));b.child(prefs,ro.root)
        var notes=form_field(b,key_of("gallery_notes",25u64),field(input_props("Notes","Line one\nLine two","","",false,false,false,false,"gallery_notes"),false,false,true,3u32,"gallery_notes"));b.child(prefs,notes.root)
        var errs=vector<FormError>();errs.push(FormError.make("Email","Enter a valid email",CommandId.make(9301u32)));errs.push(FormError.make("Display name","Name is required",CommandId.make(0u32)))
        var sum=form_error_summary(b,key_of("gallery_summary",4u64),FormErrorSummaryProps.make(errs.as_span(),CommandId.make(9302u32),"Please fix the following errors","","gallery_summary"));if(sum.is_valid()){b.child(f.body,sum)}
        var acts=form_actions(b,key_of("gallery_actions",5u64),FormActionsProps.make("Save changes",CommandId.make(9303u32),CommandId.make(9304u32),"Discard",false,false,ButtonVariant.Primary,Justify.End,"gallery_actions"));b.child(f.body,acts)
        return Result.Ok<NodeId,UiError>(root)
    }
    public func update(&mut self,ev:&UiEvent,ctx:&mut UiCtx):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func paint(&self,frame:&FrameInfo,canvas:CanvasPaint,p:&mut Painter):Result<Unit,UiError>{return Result.Ok<Unit,UiError>(Unit{})}
    public func on_close(&mut self,frame:&FrameInfo,ctx:&mut UiCtx):CloseAction{return CloseAction.Allow}
}
func expected_forms_hash(name:string_view) : u64 {
    if(name.equals_with_len("forms_light_1x.png",18u)){return 0xaedf912de3e51119u64}
    if(name.equals_with_len("forms_light_2x.png",18u)){return 0x84ecbbb270b7ce2bu64}
    if(name.equals_with_len("forms_dark_1x.png",17u)){return 0x4f013b561a5d6d99u64}
    if(name.equals_with_len("forms_dark_2x.png",17u)){return 0x2fb21e7010c6c4a6u64}
    if(name.equals_with_len("forms_light_compact_1x.png",26u)){return 0xe262643e3711fec9u64}
    if(name.equals_with_len("forms_light_compact_2x.png",26u)){return 0x94007e753ef60acbu64}
    if(name.equals_with_len("forms_dark_compact_1x.png",25u)){return 0x57ba97e6ce117ea9u64}
    if(name.equals_with_len("forms_dark_compact_2x.png",25u)){return 0x1c6051b6d1320ee6u64}
    if(name.equals_with_len("forms_light_text200_1x.png",26u)){return 0x9439017ed772f6cbu64}
    if(name.equals_with_len("forms_dark_text200_1x.png",25u)){return 0x4eeb500fe1458302u64}
    return 0u64
}
func render_forms_gallery(name:string_view,dark:bool,compact:bool,scale:float,update:bool) : bool {
    var text200=name.contains(&string_view("text200"))
    ui_internal::style_store_reset();var o=Options.make();o.width=900;o.height=1050;o.headless=true;o.fixed_time=true;o.max_frames=1u32;o.scale=scale;o.font_file="lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf";if(dark){o.theme=ThemeMode.Dark};var th=Theme.light();if(dark){th=Theme.dark()};if(compact){th.set_density(Density.Compact)};if(text200){o.font_size_scale=2.0f;o.height=1900;th.set_text_scale(2.0f)};o.theme_override=Option.Some<Theme>(th)
    var out=path::PathBuf.from("/tmp/forms_gallery.png");var dir=string("lang/tests/ui/fixtures/forms/");dir.append_view(&name);var expected=path::PathBuf.from(dir.to_view());var d=path::PathBuf.from("lang/tests/ui/fixtures/forms/");var _=fs::create_dir_all(&d.as_path());if(update){out=expected}
    var app=FormsGalleryApp{compact:compact};var shot=run_headless_shot(&mut app,o,out.as_view());if(shot is Result.Err){return ffail("forms-shot")};var Ok(s)=shot else return false;if(!update && s.hash!=expected_forms_hash(name)){unsafe{printf("forms %s got=%llx\n",name.data(),s.hash)};return ffail("forms-golden")};return true
}
func forms_gallery() : bool {
    var up=false;var e=environment::get("CHEMICAL_UI_UPDATE_GOLDENS");if(e is Option.Some){var Some(v)=e else return false;up=v.to_view().equals_with_len("1",1u)}
    var names=vector<string_view>();names.push("forms_light_1x.png");names.push("forms_light_2x.png");names.push("forms_dark_1x.png");names.push("forms_dark_2x.png");names.push("forms_light_compact_1x.png");names.push("forms_light_compact_2x.png");names.push("forms_dark_compact_1x.png");names.push("forms_dark_compact_2x.png");names.push("forms_light_text200_1x.png");names.push("forms_dark_text200_1x.png")
    var i:size_t=0u;while(i<names.size()){var n=unsafe(names.get_ptr(i)[0]);var dt=string_view("dark");var ct=string_view("compact");var two=string_view("2x");var dark=n.contains(&dt);var compact=n.contains(&ct);var sc=1.0f;if(n.contains(&two)){sc=2.0f};if(!render_forms_gallery(n,dark,compact,sc,up)){return false};i=i+1u}
    return true
}
public func run() : bool {
    if(!builder_checks()){return false}
    if(!bounds_checks()){return false}
    if(!forms_gallery()){return false}
    return true
}
}
