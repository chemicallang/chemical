// P3.14 display-list -> scene-op conversion (Chemical-only).
//
// Converts a real ui_internal::DisplayList (the same list the CPU Rasterizer
// consumes) into GpuSceneOp records for the Vulkan scene compositor. Supported
// command kinds: Rect, RoundedRect, Border, Line, Gradient (linear/radial,
// rect or rounded, up to 3 stops), Shadow, Image (fit/filter/nine-slice) and
// Text (GlyphQuad runs backed by the caller's GlyphAtlas pages). ClipPush/Pop,
// TransformPush/Pop and Canvas are no-ops for the CPU rasterizer as well;
// per-command clip rectangles are converted. LayerPush/Pop fold their opacity
// into the following ops (isolated layer buffers are not recreated on GPU).
// Path, Icon and rotated/skewed transforms are counted as unsupported and
// skipped rather than fabricated.
using std::Option;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_gpu {

public struct GpuDisplayConvertStats {
    var commands_total : u32
    var commands_converted : u32
    var commands_skipped : u32
    var ignored_control : u32
    var unsupported_path : u32
    var unsupported_icon : u32
    var unsupported_transform : u32
    var unsupported_gradient : u32
    var unsupported_image : u32
    var glyph_quads : u32
    var glyph_pages : u32
    var image_sources : u32
}

public struct GpuOwnedGlyphPage {
    var page : u32
    var width : u32
    var height : u32
    var pixels : vector<u8>
}

public struct GpuOwnedImageSource {
    var source : u32
    var width : u32
    var height : u32
    var channels : u32
    var pixels : vector<u8>
    var handle_index : u32
    var handle_generation : u32
}

public struct GpuDisplayScene {
    var ops : vector<GpuSceneOp>
    var pages : vector<GpuOwnedGlyphPage>
    var sources : vector<GpuOwnedImageSource>
    var stats : GpuDisplayConvertStats
}

func ds_stats_empty() : GpuDisplayConvertStats {
    return GpuDisplayConvertStats {
        commands_total : 0u32, commands_converted : 0u32, commands_skipped : 0u32,
        ignored_control : 0u32, unsupported_path : 0u32, unsupported_icon : 0u32,
        unsupported_transform : 0u32, unsupported_gradient : 0u32,
        unsupported_image : 0u32, glyph_quads : 0u32, glyph_pages : 0u32,
        image_sources : 0u32
    }
}

func ds_transform_ok(c : &ui_internal::DisplayCommand) : bool {
    var m0 = c.transform.m[0]
    var m1 = c.transform.m[1]
    var m2 = c.transform.m[2]
    var m3 = c.transform.m[3]
    if(m1 != 0.0f || m2 != 0.0f) { return false }
    if(!scene_is_finite(m0) || !scene_is_finite(m3)) { return false }
    if(m0 <= 0.0f || m3 <= 0.0f) { return false }
    var d = m0 - m3
    if(d < 0.0f) { d = 0.0f - d }
    return d <= 0.0001f
}

func ds_scale(c : &ui_internal::DisplayCommand, extra : float) : float {
    return c.transform.m[0] * extra
}

func ds_tx(c : &ui_internal::DisplayCommand, extra : float) : float {
    return c.transform.m[4] * extra
}

func ds_ty(c : &ui_internal::DisplayCommand, extra : float) : float {
    return c.transform.m[5] * extra
}

func ds_rect(r : Rect, c : &ui_internal::DisplayCommand, extra : float) : Rect {
    var s = ds_scale(c, extra)
    return Rect.new(r.x * s + ds_tx(c, extra), r.y * s + ds_ty(c, extra),
                    r.w * s, r.h * s)
}

func ds_point_x(x : float, c : &ui_internal::DisplayCommand, extra : float) : float {
    return x * ds_scale(c, extra) + ds_tx(c, extra)
}

func ds_point_y(y : float, c : &ui_internal::DisplayCommand, extra : float) : float {
    return y * ds_scale(c, extra) + ds_ty(c, extra)
}

// Mirrors raster_clip_xf: clip rects take only the linear part of the command
// transform, never its translation.
func ds_clip(c : &ui_internal::DisplayCommand, extra : float) : Rect {
    var sx = c.transform.m[0] * extra
    var sy = c.transform.m[3] * extra
    var x0 = c.clip.x * sx
    var y0 = c.clip.y * sy
    var x1 = (c.clip.x + c.clip.w) * sx
    var y1 = (c.clip.y + c.clip.h) * sy
    if(x1 < x0) { var t = x0; x0 = x1; x1 = t }
    if(y1 < y0) { var t2 = y0; y0 = y1; y1 = t2 }
    return Rect.from_ltrb(x0, y0, x1, y1)
}

func ds_clip_plain(c : &ui_internal::DisplayCommand, extra : float) : Rect {
    return Rect.new(c.clip.x * extra, c.clip.y * extra,
                    c.clip.w * extra, c.clip.h * extra)
}

func ds_add_page(scene : &mut GpuDisplayScene,
                 atlas : *mut ui_internal::GlyphAtlas, page : u32) : bool {
    var i : size_t = 0u
    while(i < scene.pages.size()) {
        var p = scene.pages.at_ref(i)
        if(p.page == page) { return true }
        i = i + 1u
    }
    if(atlas == null) { return false }
    if(scene.pages.size() >= (GPU_GLYPH_MAX_PAGES as usize)) { return false }
    var atlas_ref = unsafe(&*atlas)
    var psize = atlas_ref.page_pixel_size()
    var view_opt = atlas_ref.page_view(page)
    if(view_opt is Option.None) { return false }
    var Some(view) = view_opt else return false
    var pixels = vector<u8>()
    var n = view.size()
    pixels.resize(n)
    var src = view.data()
    var dst = pixels.mutable_data()
    var j : size_t = 0u
    while(j < n) {
        unsafe { dst[j] = src[j] }
        j = j + 1u
    }
    var entry = GpuOwnedGlyphPage { page : page, width : psize, height : psize,
                                    pixels : pixels }
    scene.pages.push(entry)
    scene.stats.glyph_pages = scene.stats.glyph_pages + 1u32
    return true
}

func ds_add_source(scene : &mut GpuDisplayScene, handle : ImageHandle) : i32 {
    var hidx = handle.index()
    var hgen = handle.generation()
    var i : size_t = 0u
    while(i < scene.sources.size()) {
        var p = scene.sources.at_ref(i)
        if(p.handle_index == hidx && p.handle_generation == hgen) {
            return p.source as i32
        }
        i = i + 1u
    }
    if(scene.sources.size() >= (GPU_IMAGE_MAX_SOURCES as usize)) {
        return -1i32
    }
    var info = ui_internal::image_store_info(handle)
    if(!info.valid || info.pixels == null || info.width == 0u32 || info.height == 0u32) {
        return -1i32
    }
    if(info.channels < 1u32 || info.channels > 4u32) {
        return -1i32
    }
    var n = (info.width as size_t) * (info.height as size_t) * (info.channels as size_t)
    var pixels = vector<u8>()
    pixels.resize(n)
    var dst = pixels.mutable_data()
    var j : size_t = 0u
    while(j < n) {
        unsafe { dst[j] = info.pixels[j] }
        j = j + 1u
    }
    var id = scene.sources.size() as u32
    var entry = GpuOwnedImageSource {
        source : id, width : info.width, height : info.height,
        channels : info.channels, pixels : pixels,
        handle_index : hidx, handle_generation : hgen
    }
    scene.sources.push(entry)
    scene.stats.image_sources = scene.stats.image_sources + 1u32
    return id as i32
}

func ds_push_with_clip(scene : &mut GpuDisplayScene, op : GpuSceneOp,
                       c : &ui_internal::DisplayCommand, extra : float) {
    var out = op
    if(c.has_clip) {
        out.with_clip(ds_clip(c, extra))
    }
    scene.ops.push(out)
}

// Safe additive view wrapper over the raw display_scene_convert entry point.
public func convert_display_list(list : &ui_internal::DisplayList,
                                 atlas : &ui_internal::GlyphAtlas,
                                 extra_scale : float = 1.0f) : GpuDisplayScene {
    return unsafe(display_scene_convert(list, unsafe(atlas as *mut ui_internal::GlyphAtlas), extra_scale))
}
public unsafe func display_scene_convert(list : &ui_internal::DisplayList,
                                  atlas : *mut ui_internal::GlyphAtlas,
                                  extra_scale : float = 1.0f) : GpuDisplayScene {
    var scene = GpuDisplayScene {
        ops : vector<GpuSceneOp>(), pages : vector<GpuOwnedGlyphPage>(),
        sources : vector<GpuOwnedImageSource>(), stats : ds_stats_empty()
    }
    var extra = extra_scale
    if(!scene_is_finite(extra) || extra <= 0.0f) { extra = 1.0f }
    scene.stats.commands_total = list.commands.size() as u32
    var layer_opacity : float = 1.0f
    var layer_stack = zeroed<[16]float>()
    var layer_count : u8 = 0u8
    var ci : size_t = 0u
    while(ci < list.commands.size()) {
        var c = unsafe(list.commands.get_ptr(ci)[0])
        if(c.kind == ui_internal::DisplayCommandKind.ClipPush ||
           c.kind == ui_internal::DisplayCommandKind.ClipPop ||
           c.kind == ui_internal::DisplayCommandKind.TransformPush ||
           c.kind == ui_internal::DisplayCommandKind.TransformPop ||
           c.kind == ui_internal::DisplayCommandKind.Canvas) {
            scene.stats.ignored_control = scene.stats.ignored_control + 1u32
            ci = ci + 1u
            continue
        }
        if(c.kind == ui_internal::DisplayCommandKind.LayerPush) {
            if(layer_count < 16u8) {
                layer_stack[layer_count as usize] = layer_opacity
                layer_count = layer_count + 1u8
                layer_opacity = layer_opacity * scene_clamp_unit(c.opacity)
            }
            scene.stats.ignored_control = scene.stats.ignored_control + 1u32
            ci = ci + 1u
            continue
        }
        if(c.kind == ui_internal::DisplayCommandKind.LayerPop) {
            if(layer_count > 0u8) {
                layer_count = layer_count - 1u8
                layer_opacity = layer_stack[layer_count as usize]
            }
            scene.stats.ignored_control = scene.stats.ignored_control + 1u32
            ci = ci + 1u
            continue
        }

        var cmd_ok = true
        if(!ds_transform_ok(&c)) {
            scene.stats.unsupported_transform = scene.stats.unsupported_transform + 1u32
            scene.stats.commands_skipped = scene.stats.commands_skipped + 1u32
            ci = ci + 1u
            continue
        }
        var s = ds_scale(&c, extra)
        var opa = c.opacity * layer_opacity
        if(c.kind == ui_internal::DisplayCommandKind.Rect) {
            ds_push_with_clip(&mut scene,
                GpuSceneOp.rect(ds_rect(c.rect, &c, extra), c.color, opa), &c, extra)
        } else if(c.kind == ui_internal::DisplayCommandKind.RoundedRect) {
            ds_push_with_clip(&mut scene,
                GpuSceneOp.rounded_rect(ds_rect(c.rect, &c, extra), c.radius * s,
                                        c.color, opa), &c, extra)
        } else if(c.kind == ui_internal::DisplayCommandKind.Border) {
            ds_push_with_clip(&mut scene,
                GpuSceneOp.border(ds_rect(c.rect, &c, extra), c.radius * s,
                                  c.width * extra, c.color, opa), &c, extra)
        } else if(c.kind == ui_internal::DisplayCommandKind.Line) {
            var p0 = Point.new(ds_point_x(c.p0.x, &c, extra),
                               ds_point_y(c.p0.y, &c, extra))
            var p1 = Point.new(ds_point_x(c.p1.x, &c, extra),
                               ds_point_y(c.p1.y, &c, extra))
            ds_push_with_clip(&mut scene,
                GpuSceneOp.line(p0, p1, c.width * s, c.color, opa), &c, extra)
        } else if(c.kind == ui_internal::DisplayCommandKind.Shadow) {
            ds_push_with_clip(&mut scene,
                GpuSceneOp.shadow(ds_rect(c.rect, &c, extra), c.radius * s,
                                  Point.new(c.p0.x * s, c.p0.y * s),
                                  c.p1.x * s, c.p1.y * s, c.color, opa), &c, extra)
        } else if(c.kind == ui_internal::DisplayCommandKind.Gradient) {
            if(c.has_path_gradient) {
                scene.stats.unsupported_path = scene.stats.unsupported_path + 1u32
                cmd_ok = false
            } else if(c.gradient_index >= (list.gradients.size() as u32)) {
                scene.stats.unsupported_gradient = scene.stats.unsupported_gradient + 1u32
                cmd_ok = false
            } else {
                var gptr = list.gradients.get_ptr(c.gradient_index as size_t)
                var dst = ds_rect(c.rect, &c, extra)
                var grad_rad = c.radius * s
                var pushed = false
                switch(gptr) {
                    Linear(a, b, ss) => {
                        if(ss.size() > 3u || ss.size() == 0u) {
                            scene.stats.unsupported_gradient  = scene.stats.unsupported_gradient + 1u32
                            cmd_ok = false
                        } else {
                            var op = GpuSceneOp.linear_gradient(dst,
                                Point.new(ds_point_x(a.x, &c, extra),
                                          ds_point_y(a.y, &c, extra)),
                                Point.new(ds_point_x(b.x, &c, extra),
                                          ds_point_y(b.y, &c, extra)),
                                ss.as_span(), opa, grad_rad)
                            ds_push_with_clip(&mut scene, op, &c, extra)
                            pushed = true
                        }
                    }
                    Radial(center, radius, ss) => {
                        if(ss.size() > 3u || ss.size() == 0u) {
                            scene.stats.unsupported_gradient  = scene.stats.unsupported_gradient + 1u32
                            cmd_ok = false
                        } else {
                            var op = GpuSceneOp.radial_gradient(dst,
                                Point.new(ds_point_x(center.x, &c, extra),
                                          ds_point_y(center.y, &c, extra)),
                                radius * s, ss.as_span(), opa, grad_rad)
                            ds_push_with_clip(&mut scene, op, &c, extra)
                            pushed = true
                        }
                    }
                }
                if(!pushed && cmd_ok) {
                    scene.stats.unsupported_gradient  = scene.stats.unsupported_gradient + 1u32
                    cmd_ok = false
                }
            }
        } else if(c.kind == ui_internal::DisplayCommandKind.Image) {
            var sinfo = ui_internal::image_store_info(c.image)
            if(!sinfo.valid || sinfo.pixels == null || sinfo.width == 0u32 ||
               sinfo.height == 0u32) {
                scene.stats.unsupported_image = scene.stats.unsupported_image + 1u32
                cmd_ok = false
            } else {
                var sid = ds_add_source(&mut scene, c.image)
                if(sid < 0i32) {
                    scene.stats.unsupported_image = scene.stats.unsupported_image + 1u32
                    cmd_ok = false
                } else {
                    var ic = c
                    ic.transform = Transform2D.identity()
                    ic.rect = ds_rect(c.rect, &c, extra)
                    ic.nine_slice.dst_left = c.nine_slice.dst_left * s
                    ic.nine_slice.dst_top = c.nine_slice.dst_top * s
                    ic.nine_slice.dst_right = c.nine_slice.dst_right * s
                    ic.nine_slice.dst_bottom = c.nine_slice.dst_bottom * s
                    var qopt = GpuImageQuad.from_display_command_quads(&ic, sinfo, sid as u32)
                    if(qopt is Option.None) {
                        scene.stats.unsupported_image  = scene.stats.unsupported_image + 1u32
                        cmd_ok = false
                    } else {
                        var Some(quads) = qopt else return scene
                        var qi : size_t = 0u
                        while(qi < quads.size()) {
                            var q = unsafe(quads.get_ptr(qi)[0])
                            q.opacity = q.opacity * layer_opacity
                            var op = GpuSceneOp.image_quad(&q)
                            // Image quads already carry the transformed dst rect.
                            if(c.has_clip) { op.with_clip(ds_clip(&c, extra)) }
                            scene.ops.push(op)
                            qi = qi + 1u
                        }
                    }
                }
            }
        } else if(c.kind == ui_internal::DisplayCommandKind.Text) {
            if(c.text_transformed) {
                scene.stats.unsupported_transform  = scene.stats.unsupported_transform + 1u32
                cmd_ok = false
            } else {
                var end = c.glyph_start + c.glyph_count
                if(end > (list.glyphs.size() as u32)) {
                    end = list.glyphs.size() as u32
                }
                if(c.glyph_start >= (list.glyphs.size() as u32)) {
                    // Empty text run: nothing to draw.
                } else {
                    var gi = c.glyph_start
                    while(gi < end) {
                        var q = unsafe(list.glyphs.get_ptr(gi as size_t)[0])
                        if(!ds_add_page(&mut scene, atlas, q.entry.page)) {
                            scene.stats.unsupported_image  = scene.stats.unsupported_image + 1u32
                            cmd_ok = false
                        } else {
                            var g = GpuGlyph.from_quad_cpu_origin(&q)
                            var op = GpuSceneOp.blank(GpuSceneOpKind.Glyph)
                            op.dst = Rect.new(g.x * extra, g.y * extra,
                                              g.width * extra, g.height * extra)
                            op.color = g.color
                            op.opacity = g.opacity * layer_opacity
                            op.u0 = g.u0; op.v0 = g.v0
                            op.u1 = g.u1; op.v1 = g.v1
                            op.page = g.page
                            if(c.has_clip) { op.with_clip(ds_clip_plain(&c, extra)) }
                            scene.ops.push(op)
                            scene.stats.glyph_quads = scene.stats.glyph_quads + 1u32
                        }
                        gi = gi + 1u32
                    }
                }
            }
        } else if(c.kind == ui_internal::DisplayCommandKind.Path) {
            scene.stats.unsupported_path = scene.stats.unsupported_path + 1u32
            cmd_ok = false
        } else if(c.kind == ui_internal::DisplayCommandKind.Icon) {
            scene.stats.unsupported_icon = scene.stats.unsupported_icon + 1u32
            cmd_ok = false
        } else {
            scene.stats.unsupported_image = scene.stats.unsupported_image + 1u32
            cmd_ok = false
        }
        if(cmd_ok) {
            scene.stats.commands_converted = scene.stats.commands_converted + 1u32
        } else {
            scene.stats.commands_skipped = scene.stats.commands_skipped + 1u32
        }
        ci = ci + 1u
    }
    return scene
}

func ds_desc_device_copy(desc : &GpuSceneDesc) : GpuSceneDesc {
    var d = GpuSceneDesc.make(desc.width, desc.height)
    d.clear = desc.clear
    d.selection = desc.selection
    d.device_index = desc.device_index
    d.allow_software = desc.allow_software
    d.format = desc.format
    d.atlas_page = desc.atlas_page
    d.atlas_width = desc.atlas_width
    d.atlas_height = desc.atlas_height
    d.source_id = desc.source_id
    d.source_width = desc.source_width
    d.source_height = desc.source_height
    d.source_channels = desc.source_channels
    d.inject_bad_vertex_buffer = desc.inject_bad_vertex_buffer
    d.inject_bad_index_buffer = desc.inject_bad_index_buffer
    d.inject_bad_shader = desc.inject_bad_shader
    d.inject_bad_pipeline = desc.inject_bad_pipeline
    d.inject_bad_draw = desc.inject_bad_draw
    d.inject_bad_readback = desc.inject_bad_readback
    d.inject_bad_sampler = desc.inject_bad_sampler
    d.inject_bad_descriptor = desc.inject_bad_descriptor
    d.inject_bad_atlas_upload = desc.inject_bad_atlas_upload
    d.inject_bad_source_upload = desc.inject_bad_source_upload
    d.loader_path = string(desc.loader_path.to_view())
    d.inject_device_lost_submit_count = desc.inject_device_lost_submit_count
    d.inject_device_lost_fence_count = desc.inject_device_lost_fence_count
    d.inject_out_of_memory_submit_count = desc.inject_out_of_memory_submit_count
    d.inject_out_of_memory_fence_count = desc.inject_out_of_memory_fence_count
    d.scale = 1.0f
    return d
}

func ds_cpu_fallback(desc : &GpuSceneDesc, list : &ui_internal::DisplayList,
                     atlas : *mut ui_internal::GlyphAtlas,
                     attempts : u32, last_status : GpuSceneStatus) : GpuSceneResult {
    var out = GpuSceneResult.empty()
    var required64 = (desc.width as u64) * (desc.height as u64) * 4u64
    if(desc.width == 0u32 || desc.height == 0u32 || required64 > 0xFFFFFFFFu64) {
        var started = std::chrono::Instant.now()
        scene_fail(&mut out, GpuSceneStatus.InvalidArgument,
                   "CPU fallback requires a valid bounded target extent", &started)
        out.gpu_attempts = attempts
        out.gpu_last_status = last_status
        return out
    }
    var required = required64 as u32
    var buf = ui_internal::ColorBuffer.new(desc.width, desc.height)
    unsafe(ui_internal::raster_fill(&raw mut buf, desc.clear))
    var full = Rect.new(0.0f, 0.0f, desc.width as float, desc.height as float)
    if(atlas != null) {
        var raster = unsafe(ui_internal::Rasterizer.new_with_atlas(&raw mut buf, atlas))
        var _ = raster.render_tile(list, full, false)
    } else {
        var raster2 = unsafe(ui_internal::Rasterizer.new(&raw mut buf))
        var _ = raster2.render_tile(list, full, false)
    }
    out.status = GpuSceneStatus.Ok
    out.width = desc.width
    out.height = desc.height
    out.bytes = required
    out.format = GpuPipelineFormat.Rgba8Unorm
    out.device_index = 0xFFFFFFFFu32
    out.device_name = string("CPU Rasterizer fallback")
    out.software = true
    out.pixels.resize(required64 as usize)
    var dst = out.pixels.mutable_data()
    var src = buf.pixels.data()
    var i : size_t = 0u
    while(i < buf.pixels.size()) {
        unsafe { dst[i] = src[i] }
        i = i + 1u
    }
    out.cpu_fallback = true
    out.gpu_attempts = attempts
    out.gpu_last_status = last_status
    out.message = string("GPU device lost/out-of-memory: rendered with CPU Rasterizer fallback")
    return out
}

public const GPU_FALLBACK_MAX_ATTEMPTS : u32 = 3u32

public unsafe func scene_draw_display_list_recovering(desc : &GpuSceneDesc,
                                               list : &ui_internal::DisplayList,
                                               atlas : *mut ui_internal::GlyphAtlas,
                                               extra_scale : float = 1.0f) : GpuSceneResult {
    var conv = unsafe(display_scene_convert(list, atlas, extra_scale))
    var pages = vector<GpuGlyphPage>()
    var pi : size_t = 0u
    while(pi < conv.pages.size()) {
        var pg = conv.pages.at_ref(pi)
        pages.push(GpuGlyphPage.make(pg.page, pg.width, pg.height, pg.pixels.as_span()))
        pi = pi + 1u
    }
    var sources = vector<GpuImageSource>()
    var si : size_t = 0u
    while(si < conv.sources.size()) {
        var src = conv.sources.at_ref(si)
        sources.push(GpuImageSource.make(src.source, src.width, src.height,
                                         src.channels, src.pixels.as_span()))
        si = si + 1u
    }
    var d = ds_desc_device_copy(desc)
    var lost_submit : u8 = d.inject_device_lost_submit_count
    var lost_fence : u8 = d.inject_device_lost_fence_count
    var oom_submit : u8 = d.inject_out_of_memory_submit_count
    var oom_fence : u8 = d.inject_out_of_memory_fence_count
    var attempts : u32 = 0u32
    var last_status = GpuSceneStatus.Ok
    while(attempts < GPU_FALLBACK_MAX_ATTEMPTS) {
        attempts = attempts + 1u32
        var res = scene_draw_impl_ex(&d, pages.data(), pages.size() as u32,
                                     sources.data(), sources.size() as u32,
                                     conv.ops.as_span(),
                                     lost_submit, oom_submit, lost_fence, oom_fence)
        res.gpu_attempts = attempts
        if(res.ok()) {
            res.cpu_fallback = false
            res.gpu_last_status = GpuSceneStatus.Ok
            return res
        }
        last_status = res.status
        if(res.status != GpuSceneStatus.DeviceLost &&
           res.status != GpuSceneStatus.OutOfMemory) {
            res.gpu_last_status = res.status
            return res
        }
        if(res.status == GpuSceneStatus.DeviceLost) {
            if(lost_submit > 0u8) { lost_submit = lost_submit - 1u8 }
            else if(lost_fence > 0u8) { lost_fence = lost_fence - 1u8 }
        } else {
            if(oom_submit > 0u8) { oom_submit = oom_submit - 1u8 }
            else if(oom_fence > 0u8) { oom_fence = oom_fence - 1u8 }
        }
    }
    return ds_cpu_fallback(&d, list, atlas, attempts, last_status)
}

public unsafe func scene_draw_display_list(desc : &GpuSceneDesc,
                                    list : &ui_internal::DisplayList,
                                    atlas : *mut ui_internal::GlyphAtlas,
                                    extra_scale : float = 1.0f) : GpuSceneResult {
    var conv = unsafe(display_scene_convert(list, atlas, extra_scale))
    var pages = vector<GpuGlyphPage>()
    var pi : size_t = 0u
    while(pi < conv.pages.size()) {
        var pg = conv.pages.at_ref(pi)
        pages.push(GpuGlyphPage.make(pg.page, pg.width, pg.height, pg.pixels.as_span()))
        pi = pi + 1u
    }
    var sources = vector<GpuImageSource>()
    var si : size_t = 0u
    while(si < conv.sources.size()) {
        var src = conv.sources.at_ref(si)
        sources.push(GpuImageSource.make(src.source, src.width, src.height,
                                         src.channels, src.pixels.as_span()))
        si = si + 1u
    }
    var d = ds_desc_device_copy(desc)
    return scene_draw_impl(&d, pages.data(), pages.size() as u32,
                           sources.data(), sources.size() as u32, conv.ops.as_span())
}

} // namespace ui_gpu
