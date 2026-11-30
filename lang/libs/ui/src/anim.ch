// P2.10 deterministic keyed animation core. Time is supplied by the caller;
// there is no wall clock, sleeping, or hidden thread.
using std::vector;
using std::Option;

public enum AnimationCurve { Linear, EaseIn, EaseOut, EaseInOut, Spring }

@direct_init
public struct AnimEntry {
    var key : Key
    var prop : AnimProperty
    var from : float
    var to : float
    var current : float
    var start_ms : double
    var spec : AnimationSpec
    var active : bool
    var seen : bool
}

@direct_init
public struct ColorAnimEntry {
    var key : Key
    var prop : AnimProperty
    var from : u32
    var to : u32
    var current : u32
    var start_ms : double
    var spec : AnimationSpec
    var active : bool
    var seen : bool
}

@direct_init
public struct AnimationStats {
    var entries : u32
    var active : u32
    var ticks : u64
    var starts : u64
    var retargets : u64
    var finishes : u64
    var evictions : u64
}

@direct_init
public struct AnimationState {
    var entries : vector<AnimEntry>
    var colors : vector<ColorAnimEntry>
    var now_ms : double
    var reduced_motion : bool
    var max_entries : u32
    var ticks : u64
    var starts : u64
    var retargets : u64
    var finishes : u64
    var evictions : u64

    public func new() : AnimationState {
        return AnimationState { entries : vector<AnimEntry>(), colors : vector<ColorAnimEntry>(), now_ms : 0.0,
            reduced_motion : false, max_entries : 4096u32,
            ticks : 0u64, starts : 0u64, retargets : 0u64, finishes : 0u64, evictions : 0u64 }
    }
    public func stats(&self) : AnimationStats {
        unsafe {
        var a:u32=0u32;var i:size_t=0u
        while(i<self.entries.size()){if(self.entries.get_ptr(i)[0].active){a=a+1u32};i=i+1u}
        var ci:size_t=0u
        while(ci<self.colors.size()){if(self.colors.get_ptr(ci)[0].active){a=a+1u32};ci=ci+1u}
        return AnimationStats{entries:(self.entries.size()+self.colors.size()) as u32,active:a,ticks:self.ticks,starts:self.starts,retargets:self.retargets,finishes:self.finishes,evictions:self.evictions}
        }
    }
    public func active(&self) : bool {
        unsafe {
        var i:size_t=0u
        while(i<self.entries.size()){if(self.entries.get_ptr(i)[0].active){return true};i=i+1u}
        var ci:size_t=0u
        while(ci<self.colors.size()){if(self.colors.get_ptr(ci)[0].active){return true};ci=ci+1u}
        return false
        }
    }
    public func begin_frame(&mut self, now_ms : double, reduced : bool) {
        unsafe {
        self.now_ms=now_ms;self.reduced_motion=reduced;self.ticks=self.ticks+1u64
        var i:size_t=0u
        while(i<self.entries.size()){self.entries.get_ptr(i)[0].seen=false;i=i+1u}
        var ci:size_t=0u
        while(ci<self.colors.size()){self.colors.get_ptr(ci)[0].seen=false;ci=ci+1u}
        }
    }
    func find(&mut self, key : Key, prop : AnimProperty) : *mut AnimEntry {
        unsafe {
        var i:size_t=0u
        while(i<self.entries.size()){
            var e=self.entries.get_ptr(i)
            if(e.prop==prop && e.key.equals_key(key)){return e}
            i=i+1u
        }
        return null
        }
    }
    public func sample(&mut self, key : Key, prop : AnimProperty, to : float, spec : AnimationSpec, base : float) : float {
        unsafe {
        var e=self.find(key,prop)
        if(e==null){
            if(self.entries.size() >= self.max_entries as size_t){self.evictions=self.evictions+1u64;return base}
            self.entries.push(AnimEntry{key:key,prop:prop,from:base,to:to,current:base,start_ms:self.now_ms,spec:spec,active:true,seen:true})
            e=self.entries.get_ptr(self.entries.size()-1u);self.starts=self.starts+1u64
        } else {
            e.seen=true
            if(e.to != to || e.spec.duration.ms != spec.duration.ms || e.spec.easing != spec.easing || e.spec.delay.ms != spec.delay.ms || e.spec.repeat != spec.repeat || e.spec.alternate != spec.alternate){
                e.from=e.current;e.to=to;e.start_ms=self.now_ms;e.spec=spec;e.active=true;self.retargets=self.retargets+1u64
            }
        }
        if(self.reduced_motion || spec.duration.ms <= 0.0f || spec.duration.ms != spec.duration.ms){
            e.current=to;e.active=false;return to
        }
        var dur=spec.duration.ms;if(dur<0.0f){dur=0.0f};if(dur>600000.0f){dur=600000.0f}
        var delay=spec.delay.ms;if(delay<0.0f){delay=0.0f};if(delay>600000.0f){delay=600000.0f}
        var repeat=spec.repeat;if(repeat>1000u32){repeat=1000u32}
        var total=dur*(repeat as float+1.0f)
        var elapsed=(self.now_ms-e.start_ms)-delay
        if(elapsed<0.0){e.current=e.from;e.active=true;return e.current}
        if(elapsed>=total){e.current=to;e.active=false;self.finishes=self.finishes+1u64;return to}
        var iter=((elapsed/dur) as u32);if(iter>repeat){iter=repeat}
        var local=((elapsed-(dur as double)*(iter as double))/(dur as double)) as float;if(local<0.0f){local=0.0f};if(local>1.0f){local=1.0f}
        if(spec.alternate && (iter&1u32)==1u32){local=1.0f-local}
        var eased=animation_ease(spec.easing,local)
        e.current=e.from+(to-e.from)*eased
        e.active=true
        return e.current
        }
    }
    func find_color(&mut self, key : Key, prop : AnimProperty) : *mut ColorAnimEntry {
        unsafe {
        var i:size_t=0u
        while(i<self.colors.size()){var e=self.colors.get_ptr(i);if(e.prop==prop&&e.key.equals_key(key)){return e};i=i+1u}
        return null
        }
    }
    public func sample_color_packed(&mut self, key : Key, prop : AnimProperty, to : u32, spec : AnimationSpec, base : u32) : u32 {
        unsafe {
        var e=self.find_color(key,prop)
        if(e==null){
            if(self.colors.size() >= self.max_entries as size_t){self.evictions=self.evictions+1u64;return base}
            self.colors.push(ColorAnimEntry{key:key,prop:prop,from:base,to:to,current:base,start_ms:self.now_ms,spec:spec,active:true,seen:true})
            e=self.colors.get_ptr(self.colors.size()-1u);self.starts=self.starts+1u64
        } else {
            e.seen=true
            if(e.to!=to||e.spec.duration.ms!=spec.duration.ms||e.spec.easing!=spec.easing||e.spec.delay.ms!=spec.delay.ms||e.spec.repeat!=spec.repeat||e.spec.alternate!=spec.alternate){e.from=e.current;e.to=to;e.start_ms=self.now_ms;e.spec=spec;e.active=true;self.retargets=self.retargets+1u64}
        }
        if(self.reduced_motion||spec.duration.ms<=0.0f||spec.duration.ms!=spec.duration.ms){e.current=to;e.active=false;return to}
        var dur=spec.duration.ms;if(dur<0.0f){dur=0.0f};if(dur>600000.0f){dur=600000.0f}
        var delay=spec.delay.ms;if(delay<0.0f){delay=0.0f};if(delay>600000.0f){delay=600000.0f}
        var repeat=spec.repeat;if(repeat>1000u32){repeat=1000u32}
        var total=dur*(repeat as float+1.0f);var elapsed=(self.now_ms-e.start_ms)-delay
        if(elapsed<0.0){e.current=e.from;e.active=true;return e.current}
        if(elapsed>=total){e.current=to;e.active=false;self.finishes=self.finishes+1u64;return to}
        var iter=((elapsed/dur) as u32);if(iter>repeat){iter=repeat}
        var local=((elapsed-(dur as double)*(iter as double))/(dur as double)) as float;if(local<0.0f){local=0.0f};if(local>1.0f){local=1.0f}
        if(spec.alternate&&(iter&1u32)==1u32){local=1.0f-local}
        var t=animation_ease(spec.easing,local);e.current=animation_color_mix_packed(e.from,to,t);e.active=true;return e.current
        }
    }

    public func cancel(&mut self, key : Key, prop : AnimProperty) {
        unsafe {
        var e=self.find(key,prop);if(e!=null){e.active=false;e.current=e.to}
        var c=self.find_color(key,prop);if(c!=null){c.active=false;c.current=c.to}
        }
    }
    public func remove(&mut self, key : Key, prop : AnimProperty) {
        unsafe {
        var i:size_t=0u
        while(i<self.entries.size()){var e=self.entries.get_ptr(i);if(e.prop==prop&&e.key.equals_key(key)){self.entries.erase(i)}else{i=i+1u}}
        var ci:size_t=0u
        while(ci<self.colors.size()){var c=self.colors.get_ptr(ci);if(c.prop==prop&&c.key.equals_key(key)){self.colors.erase(ci)}else{ci=ci+1u}}
        }
    }
    public func prune(&mut self) {
        unsafe {
        var i:size_t=0u
        while(i<self.entries.size()){
            if(!self.entries.get_ptr(i)[0].seen){self.entries.erase(i)}else{i=i+1u}
        }
        var ci:size_t=0u
        while(ci<self.colors.size()){if(!self.colors.get_ptr(ci)[0].seen){self.colors.erase(ci)}else{ci=ci+1u}}
        }
    }
    public func clear(&mut self) { unsafe { self.entries.release();self.colors.release();self.ticks=0u64;self.starts=0u64;self.retargets=0u64;self.finishes=0u64;self.evictions=0u64 } }
}

func animation_color_byte(v : float) : u32 { if(v<=0.0f){return 0u32};if(v>=255.0f){return 255u32};return ((v+0.5f) as u32)&0xFFu32 }
public func animation_color_mix_packed(a : u32, b : u32, t : float) : u32 {
    var x=animation_clamp(t)
    var ar=(a>>24u32)&0xFFu32;var ag=(a>>16u32)&0xFFu32;var ab=(a>>8u32)&0xFFu32;var aa=a&0xFFu32
    var br=(b>>24u32)&0xFFu32;var bg=(b>>16u32)&0xFFu32;var bb=(b>>8u32)&0xFFu32;var ba=b&0xFFu32
    return (animation_color_byte(ar as float+(br as float-ar as float)*x)<<24u32)|(animation_color_byte(ag as float+(bg as float-ag as float)*x)<<16u32)|(animation_color_byte(ab as float+(bb as float-ab as float)*x)<<8u32)|animation_color_byte(aa as float+(ba as float-aa as float)*x)
}
public func animation_clamp(t : float) : float {
    if(t != t || t < 0.0f){return 0.0f};if(t>1.0f){return 1.0f};return t
}
public func animation_ease(e : Easing, t : float) : float {
    var x=animation_clamp(t)
    switch(e) {
        Easing.Linear=>{return x}
        Easing.EaseIn=>{return x*x}
        Easing.EaseOut=>{return 1.0f-(1.0f-x)*(1.0f-x)}
        Easing.EaseInOut=>{return x*x*(3.0f-2.0f*x)}
        Easing.Spring=>{var d=1.0f-x;return 1.0f-d*d*cos32(8.0f*3.141592653589793f*x)}
    }
    return x
}
