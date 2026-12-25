// binary-trees — strict 1:1 safe Chemical port of the CLBG kernel.
// 0 unsafe tokens in benchmark source. Node ownership uses std::Box and
// recursive drop instead of raw node* + malloc/free. check_tree borrows the
// tree and moves child boxes out/in temporarily (safe Option::take), preserving
// the allocation/traversal/deallocation work.

using std::Box;
using std::Option;

struct Node {
    var left : Option<Box<Node>>
    var right : Option<Box<Node>>

    // Explicit recursive destructor: v0.6.10 does not auto-generate drop glue
    // for this self-referential struct (without it the tree nodes leak).
    @delete
    func delete(&mut self) {
        self.left = Option.None<Box<Node>>()
        self.right = Option.None<Box<Node>>()
    }
}

func bottom_up_tree(depth : int) : Box<Node> {
    var root = std::box(Node {
        left : Option.None<Box<Node>>(),
        right : Option.None<Box<Node>>()
    })
    if(depth > 0) {
        root.get_mut().left = Option.Some<Box<Node>>(bottom_up_tree(depth - 1))
        root.get_mut().right = Option.Some<Box<Node>>(bottom_up_tree(depth - 1))
    }
    return root
}

func check_tree(node : &mut Node) : long {
    if(node.left is Option.Some) {
        var lopt = node.left.take()
        var ropt = node.right.take()
        var Some(lbox) = lopt else return 1
        var Some(rbox) = ropt else return 1
        var left_sum = check_tree(lbox.get_mut())
        var right_sum = check_tree(rbox.get_mut())
        node.left = Option.Some<Box<Node>>(lbox)
        node.right = Option.Some<Box<Node>>(rbox)
        return 1 + left_sum + right_sum
    }
    return 1
}

func delete_tree(tree : Box<Node>) {
    var owned = tree
}

public func main() : int {
    var max_depth = 16
    var args = environment::args()
    if(args is std::Result.Ok) {
        var Ok(argv) = args else return 2
        var opt = argv.get(1u)
        if(opt is std::Option.Some) {
            var Some(a) = opt else return 3
            var parsed = a.to_view().to_int()
            if(parsed is std::Result.Ok) {
                var Ok(v) = parsed else return 4
                if(v > 0) { max_depth = v }
            }
        }
    }
    var min_depth = 4
    if(max_depth < min_depth + 2) { max_depth = min_depth + 2 }
    var stretch_depth = max_depth + 1

    var stretch_tree = bottom_up_tree(stretch_depth)
    println(`stretch tree of depth ${stretch_depth}\t check: ${check_tree(stretch_tree.get_mut())}`)
    delete_tree(stretch_tree)

    var long_lived_tree = bottom_up_tree(max_depth)

    var depth = min_depth
    while(depth <= max_depth) {
        var iterations = (1 as long) << (max_depth - depth + min_depth)
        var total = 0 as long
        var i = 0 as long
        while(i < iterations) {
            var a = bottom_up_tree(depth)
            var b = bottom_up_tree(depth)
            total = total + check_tree(a.get_mut()) + check_tree(b.get_mut())
            delete_tree(a)
            delete_tree(b)
            i = i + 1
        }
        println(`${iterations * 2}\t trees of depth ${depth}\t check: ${total}`)
        depth = depth + 2
    }

    println(`long lived tree of depth ${max_depth}\t check: ${check_tree(long_lived_tree.get_mut())}`)
    delete_tree(long_lived_tree)
    return 0
}
