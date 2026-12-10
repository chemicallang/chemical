// P6.7 egui/eframe comparison adapter.
//
// A real eframe app with vsync disabled. Per-frame samples are the wall-clock
// interval between consecutive App::update calls after warmup, matching the
// Chemical bench's "application update callback" convention. This is still a
// different renderer: the report labels the scope and never claims a universal
// win. No number is synthesised.
use eframe::egui;
use std::io::Write;
use std::sync::OnceLock;
use std::time::Instant;

static PROCESS_START: OnceLock<Instant> = OnceLock::new();

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Static,
    List,
    Chart,
    Chat,
}

struct Scene {
    kind: Kind,
    name: String,
    width: f32,
    height: f32,
    nodes: usize,
    row_height: f32,
    font_px: f32,
    text: bool,
    velocity: f32,
    frames: usize,
    warmup: usize,
    seed: u32,
    offset_y: f32,
}

impl Default for Scene {
    fn default() -> Self {
        Self {
            kind: Kind::Static,
            name: "static-1k".into(),
            width: 1920.0,
            height: 1080.0,
            nodes: 1000,
            row_height: 0.0,
            font_px: 0.0,
            text: false,
            velocity: 0.0,
            frames: 20,
            warmup: 5,
            seed: 1,
            offset_y: 0.0,
        }
    }
}

struct App {
    scene: Scene,
    out: String,
    samples_us: Vec<u64>,
    frame_index: usize,
    last_update: Instant,
    startup_ms: f64,
    done: bool,
}

fn next_arg(args: &[String], i: &mut usize) -> String {
    if *i + 1 < args.len() {
        *i += 1;
        args[*i].clone()
    } else {
        String::new()
    }
}

fn parse_args() -> (Scene, String) {
    let mut s = Scene::default();
    let mut out = String::new();
    let args: Vec<String> = std::env::args().collect();
    let mut i = 1;
    while i < args.len() {
        let a = args[i].clone();
        match a.as_str() {
            "--scenario" => s.name = next_arg(&args, &mut i),
            "--width" => s.width = next_arg(&args, &mut i).parse().unwrap_or(s.width),
            "--height" => s.height = next_arg(&args, &mut i).parse().unwrap_or(s.height),
            "--nodes" => s.nodes = next_arg(&args, &mut i).parse().unwrap_or(s.nodes),
            "--row-height" => {
                s.row_height = next_arg(&args, &mut i).parse().unwrap_or(s.row_height)
            }
            "--font-px" => s.font_px = next_arg(&args, &mut i).parse().unwrap_or(s.font_px),
            "--text" => s.text = next_arg(&args, &mut i).parse::<u32>().unwrap_or(0) != 0,
            "--velocity" => s.velocity = next_arg(&args, &mut i).parse().unwrap_or(s.velocity),
            "--frames" => s.frames = next_arg(&args, &mut i).parse().unwrap_or(s.frames),
            "--warmup" => s.warmup = next_arg(&args, &mut i).parse().unwrap_or(s.warmup),
            "--seed" => s.seed = next_arg(&args, &mut i).parse().unwrap_or(s.seed),
            "--out" => out = next_arg(&args, &mut i),
            _ => {}
        }
        i += 1;
    }
    s.kind = match s.name.as_str() {
        "list-100k" => Kind::List,
        "chart-10k" => Kind::Chart,
        "chat-10k" => Kind::Chat,
        _ => Kind::Static,
    };
    (s, out)
}

fn rss_kb() -> i64 {
    let mut f = match std::fs::File::open("/proc/self/status") {
        Ok(f) => f,
        Err(_) => return -1,
    };
    let mut text = String::new();
    if std::io::Read::read_to_string(&mut f, &mut text).is_err() {
        return -1;
    }
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix("VmRSS:") {
            return rest
                .split_whitespace()
                .next()
                .and_then(|x| x.parse().ok())
                .unwrap_or(-1);
        }
    }
    -1
}

fn pct(sorted: &[u64], p: f64) -> f64 {
    let n = sorted.len();
    if n == 0 {
        return 0.0;
    }
    let rank = ((p / 100.0) * n as f64 + 0.999999999) as usize;
    sorted[rank.clamp(1, n) - 1] as f64
}

fn color_for(i: usize) -> egui::Color32 {
    match i % 4 {
        0 => egui::Color32::from_rgb(41, 43, 51),
        1 => egui::Color32::from_rgb(31, 33, 38),
        2 => egui::Color32::from_rgb(36, 64, 112),
        _ => egui::Color32::from_rgb(26, 26, 31),
    }
}

impl App {
    fn draw(&self, painter: &egui::Painter, rect: egui::Rect) {
        let s = &self.scene;
        painter.rect_filled(rect, 0.0, egui::Color32::from_rgb(14, 15, 18));
        match s.kind {
            Kind::Static => {
                let (pad, gap, cw, ch) = (16.0, 4.0, 48.0, 24.0);
                let mut x = rect.left() + pad;
                let mut y = rect.top() + pad;
                for i in 0..s.nodes {
                    if x + cw > rect.right() - pad {
                        x = rect.left() + pad;
                        y += ch + gap;
                    }
                    let r = egui::Rect::from_min_size(egui::pos2(x, y), egui::vec2(cw, ch));
                    painter.rect_filled(r, 4.0, color_for(i));
                    painter.rect_stroke(
                        r,
                        4.0,
                        egui::Stroke::new(1.0, egui::Color32::from_rgb(71, 77, 92)),
                        egui::StrokeKind::Inside,
                    );
                    x += cw + gap;
                }
            }
            Kind::List => {
                let pad = 16.0;
                let header = 32.0;
                let row_h = if s.row_height > 0.0 {
                    s.row_height
                } else {
                    28.0
                };
                let viewport = (s.height - 96.0).max(120.0);
                let top = rect.top() + pad + header + 8.0;
                painter.rect_filled(
                    egui::Rect::from_min_size(
                        egui::pos2(rect.left() + pad, rect.top() + pad),
                        egui::vec2(s.width - 2.0 * pad, header),
                    ),
                    0.0,
                    egui::Color32::from_rgb(26, 28, 36),
                );
                painter.text(
                    egui::pos2(rect.left() + pad + 8.0, rect.top() + pad + 7.0),
                    egui::Align2::LEFT_TOP,
                    "Release            Service     Status     Latency",
                    egui::FontId::proportional(13.0),
                    egui::Color32::from_rgb(224, 227, 235),
                );
                let clip = egui::Rect::from_min_size(
                    egui::pos2(rect.left() + pad, top),
                    egui::vec2(s.width - 2.0 * pad, viewport),
                );
                let painter = painter.with_clip_rect(clip);
                let start = ((s.offset_y / row_h).floor() as isize - 4).max(0) as usize;
                let end = (start + (viewport / row_h).ceil() as usize + 8).min(s.nodes);
                for i in start..end {
                    let y = top + i as f32 * row_h - s.offset_y;
                    let bg = if i & 1 == 1 {
                        egui::Color32::from_rgb(23, 25, 32)
                    } else {
                        egui::Color32::from_rgb(27, 29, 37)
                    };
                    painter.rect_filled(
                        egui::Rect::from_min_size(
                            egui::pos2(rect.left() + pad, y),
                            egui::vec2(s.width - 2.0 * pad, row_h),
                        ),
                        0.0,
                        bg,
                    );
                    let f = egui::FontId::proportional(13.0);
                    let c = egui::Color32::from_rgb(224, 227, 235);
                    painter.text(
                        egui::pos2(rect.left() + pad + 8.0, y + 5.0),
                        egui::Align2::LEFT_TOP,
                        format!("v2026.12.{}", i),
                        f.clone(),
                        c,
                    );
                    painter.text(
                        egui::pos2(rect.left() + pad + 268.0, y + 5.0),
                        egui::Align2::LEFT_TOP,
                        "api",
                        f.clone(),
                        c,
                    );
                    painter.text(
                        egui::pos2(rect.left() + pad + 468.0, y + 5.0),
                        egui::Align2::LEFT_TOP,
                        "Healthy",
                        f.clone(),
                        c,
                    );
                    painter.text(
                        egui::pos2(rect.left() + pad + 648.0, y + 5.0),
                        egui::Align2::LEFT_TOP,
                        format!("{} ms", 42 + (i % 17)),
                        f,
                        c,
                    );
                }
            }
            Kind::Chart => {
                let pad = 16.0;
                painter.text(
                    egui::pos2(rect.left() + pad, rect.top() + pad),
                    egui::Align2::LEFT_TOP,
                    "Chart",
                    egui::FontId::proportional(24.0),
                    egui::Color32::from_rgb(224, 227, 235),
                );
                let x0 = rect.left() + pad + 48.0;
                let y0 = rect.top() + 64.0;
                let x1 = rect.right() - pad - 16.0;
                let y1 = rect.bottom() - pad - 32.0;
                painter.rect_stroke(
                    egui::Rect::from_min_max(egui::pos2(x0, y0), egui::pos2(x1, y1)),
                    0.0,
                    egui::Stroke::new(1.0, egui::Color32::from_rgb(46, 51, 64)),
                    egui::StrokeKind::Inside,
                );
                let mut pts = Vec::with_capacity(s.nodes);
                for i in 0..s.nodes {
                    let px = i as f32 / (s.nodes.max(2) - 1) as f32;
                    let py = (50.0 + ((i * 13) % 97) as f32 + (i % 7) as f32 * 3.0) / 160.0;
                    pts.push(egui::pos2(x0 + px * (x1 - x0), y1 - py * (y1 - y0)));
                }
                painter.add(egui::Shape::line(
                    pts,
                    egui::Stroke::new(1.2, egui::Color32::from_rgb(64, 140, 242)),
                ));
                let f = egui::FontId::proportional(13.0);
                let c = egui::Color32::from_rgb(224, 227, 235);
                painter.text(
                    egui::pos2(x0 - 18.0, y1 - 8.0),
                    egui::Align2::LEFT_TOP,
                    "0",
                    f.clone(),
                    c,
                );
                painter.text(
                    egui::pos2(x1 - 34.0, y1 + 8.0),
                    egui::Align2::LEFT_TOP,
                    "9999",
                    f.clone(),
                    c,
                );
                painter.text(
                    egui::pos2(rect.left() + 4.0, y0 - 6.0),
                    egui::Align2::LEFT_TOP,
                    "160",
                    f,
                    c,
                );
            }
            Kind::Chat => {
                let pad = 16.0;
                let extent = 76.0;
                let body = 72.0;
                let viewport = (s.height - 150.0).max(120.0);
                let top = rect.top() + pad + 34.0 + 16.0;
                painter.text(
                    egui::pos2(rect.left() + pad, rect.top() + pad),
                    egui::Align2::LEFT_TOP,
                    "Messages",
                    egui::FontId::proportional(24.0),
                    egui::Color32::from_rgb(224, 227, 235),
                );
                let clip = egui::Rect::from_min_size(
                    egui::pos2(rect.left() + pad, top),
                    egui::vec2(s.width - 2.0 * pad, viewport),
                );
                let painter = painter.with_clip_rect(clip);
                let start = ((s.offset_y / extent).floor() as isize - 4).max(0) as usize;
                let end = (start + (viewport / extent).ceil() as usize + 8).min(s.nodes);
                let names = ["Ada", "Grace", "Linus", "Margaret", "Alan", "Barbara"];
                for i in start..end {
                    let y = top + i as f32 * extent - s.offset_y;
                    painter.rect_filled(
                        egui::Rect::from_min_size(
                            egui::pos2(rect.left() + pad, y),
                            egui::vec2(s.width - 2.0 * pad, body),
                        ),
                        8.0,
                        egui::Color32::from_rgb(26, 28, 36),
                    );
                    painter.circle_filled(
                        egui::pos2(rect.left() + pad + 32.0, y + 36.0),
                        16.0,
                        egui::Color32::from_rgb(56, 115, 217),
                    );
                    let c = egui::Color32::from_rgb(224, 227, 235);
                    painter.text(
                        egui::pos2(rect.left() + pad + 60.0, y + 8.0),
                        egui::Align2::LEFT_TOP,
                        names[i % 6],
                        egui::FontId::proportional(14.0),
                        c,
                    );
                    painter.text(
                        egui::pos2(rect.left() + pad + 60.0, y + 32.0),
                        egui::Align2::LEFT_TOP,
                        "Deterministic virtualized message body for the chat benchmark scene.",
                        egui::FontId::proportional(14.0),
                        c,
                    );
                }
            }
        }
    }

    fn finish(&mut self) {
        let samples = std::mem::take(&mut self.samples_us);
        let mut sorted = samples.clone();
        sorted.sort_unstable();
        let n = sorted.len();
        let mean = if n == 0 {
            0.0
        } else {
            sorted.iter().map(|x| *x as f64).sum::<f64>() / n as f64
        };
        let json = serde_json::json!({
            "schema": 1,
            "toolkit": "egui",
            "toolkit_version": format!("eframe {}", env!("CARGO_PKG_VERSION")),
            "scenario": self.scene.name.clone(),
            "status": "ok",
            "warmup_frames": self.scene.warmup,
            "frames": n,
            "samples_us": samples,
            "frame_us": {
                "samples": n,
                "p50": pct(&sorted, 50.0),
                "p95": pct(&sorted, 95.0),
                "p99": pct(&sorted, 99.0),
                "max": if n > 0 { sorted[n - 1] as f64 } else { 0.0 },
                "mean": mean,
            },
            "startup_ms": self.startup_ms,
            "rss_kb": if rss_kb() >= 0 { serde_json::Value::from(rss_kb()) } else { serde_json::Value::Null },
            "binary_bytes": null,
            "notes": ["eframe/glow windowed app, vsync disabled; frame interval is measured between App::update calls"],
            "deviations": ["the compositor present and GPU wait are outside this sample", "text uses the bundled egui font, not the Chemical pinned test font"],
        });
        if let Ok(mut f) = std::fs::File::create(&self.out) {
            let _ = f.write_all(
                serde_json::to_string_pretty(&json)
                    .unwrap_or_default()
                    .as_bytes(),
            );
            let _ = f.write_all(b"\n");
        }
        self.done = true;
    }
}

impl eframe::App for App {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if self.done {
            return;
        }
        let now = Instant::now();
        let dt_us = now.duration_since(self.last_update).as_micros() as u64;
        self.last_update = now;
        self.scene.offset_y = (self.scene.offset_y - self.scene.velocity * 0.016).max(0.0);
        egui::CentralPanel::default()
            .frame(egui::Frame::none().fill(egui::Color32::from_rgb(14, 15, 18)))
            .show(ctx, |ui| {
                let rect = ui.max_rect();
                let painter = ui.painter();
                self.draw(painter, rect);
            });
        if self.frame_index >= self.scene.warmup && self.samples_us.len() < self.scene.frames {
            if self.samples_us.is_empty() {
                self.startup_ms = PROCESS_START
                    .get()
                    .map(|t| t.elapsed().as_secs_f64() * 1000.0)
                    .unwrap_or(0.0);
            }
            self.samples_us.push(dt_us);
        }
        self.frame_index += 1;
        if self.samples_us.len() >= self.scene.frames {
            self.finish();
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
            return;
        }
        ctx.request_repaint();
    }
}

fn main() -> eframe::Result<()> {
    PROCESS_START.get_or_init(Instant::now);
    let (scene, out) = parse_args();
    if out.is_empty() {
        eprintln!("ui_compare_egui: --out is required");
        std::process::exit(2);
    }
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size(egui::vec2(scene.width, scene.height))
            .with_title("ui_compare_egui"),
        vsync: false,
        ..Default::default()
    };
    let app = App {
        scene,
        out,
        samples_us: Vec::new(),
        frame_index: 0,
        last_update: Instant::now(),
        startup_ms: 0.0,
        done: false,
    };
    eframe::run_native(
        "ui_compare_egui",
        options,
        Box::new(|_cc| Ok(Box::new(app))),
    )
}
