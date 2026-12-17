// Public runtime globals stay `window.$__uni_*` (generated code and HTML
// dispatch look them up by name), but the runtime's own references go through
// the short `U` namespace so the prefix is not repeated at every call site.
// `var` is deliberate: head and body are separate classic scripts, and a
// second `const U` would be a SyntaxError across scripts.
var U = window.$__uni = window.$__uni || {};
U.hydration_queue = window.$__uni_hydration_queue = []
U.batch_depth = 0
U.pending_instances = []
U.error = ((message, details = "", cause = null) => {
    const suffix = details ? ": " + details : "";
    const err = new Error(message + suffix);
    if(cause) err.cause = cause;
    throw err;
})
U.dispatch = ((fnName, target, props, mode = "children") => {        if(!target) {
        // A dispatch can miss its target when the server did not render the
        // component's boundary (e.g. an SSR bug, or a client-only subtree).
        // Never throw here: dispatches are emitted as sequential statements, so
        // an uncaught error would abort every later component's hydration.
        console.error("universal dispatch: mount target is missing for " + fnName + " (component was not server-rendered; skipping)");
        return;
    }
    const fn = window[fnName]
    if(fn) {
        // Memo check: if component is memoized and props haven't changed, skip mount
        if(fn.__uni_memo && target.__uni_prev_props) {
            const eq = fn.__uni_are_equal(target.__uni_prev_props, props || {});
            if(eq) return;
        }
        if(target) target.__uni_prev_props = props ? { ...props } : {};
        try {
            U.mount(target, fn, props, mode);
        } catch(err) {
            console.error("universal mount failed for component", fnName, err);
        }
    } else {
        U.hydration_queue.push([ fnName, target, props, mode ]);
    }
})
// Compact dispatch emitted by the converters: the element lookup and the
// mode string live here, so a server-rendered page spends one number and one
// name per instance instead of the getElementById boilerplate it used to
// repeat 800+ times (41% of a page bundle).
U.c = ((id, fnName, props, root) => {
    const target = root ? U.boundary('u' + id) : document.getElementById('u' + id)
    U.dispatch(fnName, target, props, root ? "root" : "children")
})
U.flush_batch = (() => {        const pending = U.pending_instances;
    for(let i = 0; i < pending.length; i++) {
        const inst = pending[i];
        inst._pendingEffects = false;
        if(inst.layoutEffects && inst.layoutEffects.length) U.run_effects(inst, inst.layoutEffects);
        if(inst.effects && inst.effects.length) U.run_effects(inst, inst.effects);
    }
    pending.length = 0;
})
U.batch = ((fn) => {
    U.batch_depth++;
    try {
        fn();
    } finally {
        U.batch_depth--;
        if(U.batch_depth === 0) U.flush_batch();
    }
})

// Public aliases: keep every `window.$__uni_*` entry point available.
window.$__uni_hydration_queue = U.hydration_queue;
window.$__uni_batch_depth = U.batch_depth;
window.$__uni_pending_instances = U.pending_instances;
window.$__uni_error = U.error;
window.$__uni_dispatch = U.dispatch;
window.$__uni_c = U.c;
window.$__uni_flush_batch = U.flush_batch;
window.$__uni_batch = U.batch;
