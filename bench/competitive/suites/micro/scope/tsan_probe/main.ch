using namespace std;

var stress_drops : int = 0;
struct StressDrop {
    var id : int
    @delete func delete(&mut self) {
        unsafe { stress_drops = stress_drops + 1 }
    }
}

public func main() : int {
    var total = 0
    var i = 0
    while(i < 16) {
        var a = 0
        var b = 0
        var c = 0
        var shared = std::arc(std::new_mutex(0))
        var shared_body = shared.clone()
        std::concurrency.scope(|&mut a, &mut b, &mut c, shared_body|(s : &mut std::concurrency.Scope) => {
            std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, a)
            std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 2 }, b)
            std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 3 }, c)
            var j = 0
            while(j < 8) {
                var sc = shared_body.clone()
                s.spawn(|sc|() => {
                    var g = sc.get().lock()
                    var p = g.get()
                    *p = *p + 1
                })
                j = j + 1
            }
            var t = std::concurrency.scoped_spawn_closure_value_in(s, |&a|() => { return *a + 100 })
            var tv = t.join()
            if(tv != 101) { *a = *a + 1000 }
            std::concurrency.scoped_spawn_closure_value_in(s, ||() => { return StressDrop { id : 1 } })
        })
        var g = shared.get().lock()
        if(a != 1 || b != 2 || c != 3 || *g.get() != 8) { return 10 }
        total = total + *g.get()
        i = i + 1
    }
    if(unsafe(stress_drops) != 16) { return 11 }
    return if(total == 128) 0 else 12
}
