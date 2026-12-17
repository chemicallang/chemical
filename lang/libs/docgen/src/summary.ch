public namespace docgen {

public struct SummaryItem {
    var title : std::string
    var link : std::string // Empty if section header only
    var children : std::vector<*mut SummaryItem>
}

public struct Summary {
    var title : std::string
    var items : std::vector<*mut SummaryItem>
}

func print_items(items : &std::vector<*mut SummaryItem>) {
    var i = 0u;
    while(i < items.size()) {
        // SAFETY: SummaryItem nodes are heap-allocated and owned by the
        // Summary tree for the whole traversal; the vectors never hold null.
        var item = unsafe(&**items.at_ref(i));
        unsafe { printf("- [%s](%s)\n", item.title.data(), item.link.data()); }
        if(!item.children.empty()) {
            unsafe { printf("\t"); }
            print_items(&item.children);
        }
        i++;
    }
}

func print_summary(s : &Summary) {
    if(!s.items.empty()) {
        print_items(&s.items);
    }
}

// Traverse MD AST to build Summary
// SUMMARY.md structure is:
// # Title
// - [Link](url)
//     - [SubLink](url)
// - Section
//     - [Link](url)

func parse_list_item(item : *mut MdListItem, arena : *mut md::Arena) : *mut SummaryItem {
    var title = std::string();
    var link = std::string();
    var children = std::vector<*mut SummaryItem>();

    // SAFETY: the md parser returns arena-owned, non-null MdListItem nodes
    // that stay valid while the caller's arena lives.
    var list_item = unsafe(&*item);

    // printf("  ListItem has %d children\n", item.children.size());

    if(list_item.children.size() > 0) {
        var i = 0u;
        while(i < list_item.children.size()) {
            var child = *list_item.children.at_ref(i);
            // SAFETY: every child is a non-null arena-owned MdNode.
            var child_ref = unsafe(&*child);
            var child_kind = child_ref.kind;
            // printf("    Child %d: kind=%d\n", i, child.kind);

            if(child_kind == MdNodeKind.Paragraph) {
                // SAFETY: kind was checked above; the node is arena-owned.
                var p = unsafe(&*(child as *mut MdParagraph));
                var j = 0u;
                while(j < p.children.size()) {
                    var node = *p.children.at_ref(j);
                    // SAFETY: paragraph children are non-null arena-owned nodes.
                    var node_ref = unsafe(&*node);
                    var node_kind = node_ref.kind;
                    if(node_kind == MdNodeKind.Link) {
                        // SAFETY: kind was checked above; the node is arena-owned.
                        var l = unsafe(&*(node as *mut MdLink));
                        link.clear();
                        link.append_view(&l.url);  // Ensure proper copy
                        var k = 0u;
                        while(k < l.children.size()) {
                            var lc = *l.children.at_ref(k);
                            // SAFETY: link children are non-null arena-owned nodes.
                            var lc_ref = unsafe(&*lc);
                            if(lc_ref.kind == MdNodeKind.Text) {
                                // SAFETY: kind was checked above; arena-owned.
                                var lc_text = unsafe(&*(lc as *mut MdText));
                                title.append_view(&lc_text.value);
                            }
                            k++;
                        }
                    } else if(node_kind == MdNodeKind.Text) {
                        // SAFETY: kind was checked above; arena-owned.
                        var node_text = unsafe(&*(node as *mut MdText));
                        title.append_view(&node_text.value);
                    }
                    j++;
                }
            } else if(child_kind == MdNodeKind.Link) {
                 // SAFETY: kind was checked above; the node is arena-owned.
                 var l = unsafe(&*(child as *mut MdLink));
                 link.clear();
                 link.append_view(&l.url);  // Ensure proper copy
                 // printf("    Found Link! URL='%s'\n", l.url.data());
                 var k = 0u;
                 while(k < l.children.size()) {
                    var lc = *l.children.at_ref(k);
                    // SAFETY: link children are non-null arena-owned nodes.
                    var lc_ref = unsafe(&*lc);
                    if(lc_ref.kind == MdNodeKind.Text) {
                         // SAFETY: kind was checked above; arena-owned.
                         var lc_text = unsafe(&*(lc as *mut MdText));
                         title.append_view(&lc_text.value);
                    }
                    k++;
                 }
            } else if(child_kind == MdNodeKind.Text) {
                 // printf("    Found Text: '%s'\n", (child as *mut MdText).value.data());
                 // SAFETY: kind was checked above; the node is arena-owned.
                 var child_text = unsafe(&*(child as *mut MdText));
                 title.append_view(&child_text.value);
            } else if(child_kind == MdNodeKind.List) {
                // SAFETY: kind was checked above; the node is arena-owned.
                var l = unsafe(&*(child as *mut MdList));
                // printf("    Found nested List with %d items\n", l.children.size());
                var j = 0u;
                while(j < l.children.size()) {
                    var subitem = parse_list_item(*l.children.at_ref(j) as *mut MdListItem, arena);
                    if(subitem != null) children.push_back(subitem);
                    j++;
                }
            }
            i++;
        }
    }

    if(title.size() == 0 && children.size() == 0) return null;

    var summary_item = new SummaryItem {
        title : std::string(),
        link : std::string(),
        children : std::vector<*mut SummaryItem>()
    };

    // SAFETY: summary_item was just allocated and is exclusively owned here.
    var si = unsafe(&mut *summary_item);

    // Explicitly copy fields after allocation
    si.title.append_view(title.to_view());
    si.link.append_view(link.to_view());
    var i2 = 0u;
    while(i2 < children.size()) {
        si.children.push_back(*children.at_ref(i2));
        i2++;
    }

    // printf("  => Created SummaryItem@%p: title='%s' link='%s' children=%d\n", summary_item, summary_item.title.c_str(), summary_item.link.c_str(), summary_item.children.size());

    return summary_item;
}

public func parse_summary(path : std::string_view) : *mut Summary {
    // SAFETY: read_entire_file is a raw filesystem API; path.data() is a valid
    // NUL-terminated string for the duration of the call.
    var result = unsafe(fs::raw::read_entire_file(path.data()));
    if(result is std.Result.Err) return null;

    var Ok(content) = result else unsafe { unreachable };
    // SAFETY: content owns size() bytes and outlives this view in this function.
    var view = unsafe(std::string_view(content.data() as *char, content.size()));

    var arena = md::Arena();

    unsafe { printf("Parsing summary from: %s\n", path.data()); }
    var tokens = md::lex(view);
    unsafe { printf("Lexed %d tokens\n", tokens.size()); }

    // SAFETY: md::parse requires a live token vector and arena; both are locals
    // here and the returned root is owned by the arena.
    var root = unsafe(md::parse(&raw tokens, &raw mut arena));
    if(root == null) {
        unsafe { printf("Parse failed (root is null)\n"); }
        return null;
    }

    var summary = new Summary {
        title : std::string("Summary"),
        items : std::vector<*mut SummaryItem>()
    };

    // SAFETY: summary was just allocated and is exclusively owned here.
    var summary_ref = unsafe(&mut *summary);
    // SAFETY: root was checked non-null and is arena-owned.
    var root_ref = unsafe(&*root);

    // Traverse root
    var i = 0u;
    while(i < root_ref.children.size()) {
        var node = *root_ref.children.at_ref(i);
        // SAFETY: root children are non-null arena-owned nodes.
        var node_ref = unsafe(&*node);
        var node_kind = node_ref.kind;
        // printf("Node kind: %d\n", node.kind);
        if(node_kind == MdNodeKind.Header) {
            // SAFETY: kind was checked above; the node is arena-owned.
            var h = unsafe(&*(node as *mut MdHeader));
            if(h.level == 1) {
                // Extract text from header children
                summary_ref.title.clear();
                var k = 0u;
                while(k < h.children.size()) {
                    var c = *h.children.at_ref(k);
                    // SAFETY: header children are non-null arena-owned nodes.
                    var c_ref = unsafe(&*c);
                    if(c_ref.kind == MdNodeKind.Text) {
                        // SAFETY: kind was checked above; arena-owned.
                        var c_text = unsafe(&*(c as *mut MdText));
                        summary_ref.title.append_view(&c_text.value);
                    }
                    k++;
                }
            }
        } else if(node_kind == MdNodeKind.List) {
            // SAFETY: kind was checked above; the node is arena-owned.
            var list = unsafe(&*(node as *mut MdList));
            unsafe { printf("Found List with %d items\n", list.children.size()); }
            var j = 0u;
            while(j < list.children.size()) {
                var item = parse_list_item(*list.children.at_ref(j) as *mut MdListItem, &raw mut arena);
                if(item != null) {
                    summary_ref.items.push_back(item);
                } else {
                    unsafe { printf("Failed to parse list item %d\n", j); }
                }
                j++;
            }
        }
        i++;
    }

    unsafe { printf("Parsed summary with %d top-level items.\n", summary_ref.items.size()); }
    return summary;
}

}
