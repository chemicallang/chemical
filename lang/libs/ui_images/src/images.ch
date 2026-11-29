// P2.8 PNG image cache facade. Synchronous v1 decode; no async/network path.
using std::string_view;

public namespace ui_images {
public func image(path : string_view) : ImageState { return ui_internal::image_store_load_path(path) }
public func image_bytes(bytes : &[u8], hash : u64) : ImageState { return ui_internal::image_store_load_bytes(bytes,hash) }
public func state(h : ImageHandle) : ImageState { return ui_internal::image_store_state(h) }
public func release(h : ImageHandle) { ui_internal::image_store_release(h) }
public func stats() : ImageCacheStats { return ui_internal::image_store_stats() }
public func reset() { ui_internal::image_store_reset() }
public func close() { ui_internal::image_store_close_global() }
}
