// P6.7 iced comparison adapter.
//
// A real iced 0.12 canvas app. Per-frame samples measure the CPU-side
// Canvas::draw geometry build; GPU submission/present and app update/view are
// outside the sample and are labelled as such in the report. No number is
// synthesised.
use iced::widget::canvas::{self, Canvas, Frame, Geometry, Path, Program, Text};
use iced::{
    Color, Command, Element, Length, Point, Rectangle, Renderer, Settings, Size, Stroke,
    Subscription, Theme,
};
use std::io::Write;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

static PROCESS_START: OnceLock<Instant> = OnceLock::new();

#[derive(Clone, Copy, PartialEq)]
enum Kind {
    Static,
    List,
    Chart,
    Chat,
}

#[derive(Clone)]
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

struct Recorder {
    out: String,
    scene_name: String,
    warmup: usize,
    frames: usize,
    samples_us: Vec<u64>,
    frame_index: usize,
    startup_ms: f64,
    done: bool,
}

#[derive(Clone)]
struct SceneCanvas {
    scene: Scene,
    rec: Arc<Mutex<Recorder>>,
}

#[derive(Debug, Clone, Copy)]
enum Message {
    Tick,
}

struct App {
    scene: Scene,
    rec: Arc<Mutex<Recorder>>,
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
    let text = match std::fs::read_to_string("/proc/self/status") {
        Ok(t) => t,
        Err(_) => return -1,
    };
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

fn color_for(i: usize) -> Color {
    match i % 4 {
        0 => Color::from_rgb(41.0 / 255.0, 43.0 / 255.0, 51.0 / 255.0),
        1 => Color::from_rgb(31.0 / 255.0, 33.0 / 255.0, 38.0 / 255.0),
        2 => Color::from_rgb(36.0 / 255.0, 64.0 / 255.0, 112.0 / 255.0),
        _ => Color::from_rgb(26.0 / 255.0, 26.0 / 255.0, 31.0 / 255.0),
    }
}

fn draw_text(frame: &mut Frame, content: String, p: Point, size: f32, color: Color) {
    frame.fill_text(Text {
        content,
        position: p,
        color,
        size,
        ..Text::default()
    });
}

fn write_record(rec: &mut Recorder) {
    let samples = std::mem::take(&mut rec.samples_us);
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
        "toolkit": "iced",
        "toolkit_version": "iced 0.12 (Cargo pinned)",
        "scenario": rec.scene_name,
        "status": "ok",
        "warmup_frames": rec.warmup,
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
        "startup_ms": rec.startup_ms,
        "rss_kb": if rss_kb() >= 0 { serde_json::Value::from(rss_kb()) } else { serde_json::Value::Null },
        "binary_bytes": null,
        "notes": ["iced/wgpu windowed app; sample is the CPU-side Canvas::draw geometry build"],
        "deviations": ["GPU submit/present and app update/view are outside the sample", "text uses the iced default font, not the Chemical pinned test font"],
    });
    if let Ok(mut f) = std::fs::File::create(&rec.out) {
        let _ = f.write_all(
            serde_json::to_string_pretty(&json)
                .unwrap_or_default()
                .as_bytes(),
        );
        let _ = f.write_all(b"\n");
    }
    rec.done = true;
}

impl Program<Message> for SceneCanvas {
    type State = ();

    fn draw(
        &self,
        _state: &Self::State,
        renderer: &Renderer,
        _theme: &Theme,
        bounds: Rectangle,
        _cursor: canvas::Cursor,
    ) -> Vec<Geometry> {
        let started = Instant::now();
        let mut frame = Frame::new(renderer, bounds.size());
        frame.fill_rectangle(
            Point::ORIGIN,
            bounds.size(),
            Color::from_rgb(14.0 / 255.0, 15.0 / 255.0, 18.0 / 255.0),
        );
        let s = &self.scene;
        let fg = Color::from_rgb(224.0 / 255.0, 227.0 / 255.0, 235.0 / 255.0);
        match s.kind {
            Kind::Static => {
                let (pad, gap, cw, ch) = (16.0, 4.0, 48.0, 24.0);
                let mut x = pad;
                let mut y = pad;
                for i in 0..s.nodes {
                    if x + cw > s.width - pad {
                        x = pad;
                        y += ch + gap;
                    }
                    frame.fill_rectangle(Point::new(x, y), Size::new(cw, ch), color_for(i));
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
                let top = pad + header + 8.0;
                frame.fill_rectangle(
                    Point::new(pad, pad),
                    Size::new(s.width - 2.0 * pad, header),
                    Color::from_rgb(26.0 / 255.0, 28.0 / 255.0, 36.0 / 255.0),
                );
                draw_text(
                    &mut frame,
                    "Release            Service     Status     Latency".into(),
                    Point::new(pad + 8.0, pad + 7.0),
                    13.0,
                    fg,
                );
                let start = ((s.offset_y / row_h).floor() as isize - 4).max(0) as usize;
                let end = (start + (viewport / row_h).ceil() as usize + 8).min(s.nodes);
                for i in start..end {
                    let y = top + i as f32 * row_h - s.offset_y;
                    let bg = if i & 1 == 1 {
                        Color::from_rgb(23.0 / 255.0, 25.0 / 255.0, 32.0 / 255.0)
                    } else {
                        Color::from_rgb(27.0 / 255.0, 29.0 / 255.0, 37.0 / 255.0)
                    };
                    frame.fill_rectangle(
                        Point::new(pad, y),
                        Size::new(s.width - 2.0 * pad, row_h),
                        bg,
                    );
                    draw_text(
                        &mut frame,
                        format!("v2026.12.{}", i),
                        Point::new(pad + 8.0, y + 5.0),
                        13.0,
                        fg,
                    );
                    draw_text(
                        &mut frame,
                        "api".into(),
                        Point::new(pad + 268.0, y + 5.0),
                        13.0,
                        fg,
                    );
                    draw_text(
                        &mut frame,
                        "Healthy".into(),
                        Point::new(pad + 468.0, y + 5.0),
                        13.0,
                        fg,
                    );
                    draw_text(
                        &mut frame,
                        format!("{} ms", 42 + (i % 17)),
                        Point::new(pad + 648.0, y + 5.0),
                        13.0,
                        fg,
                    );
                }
            }
            Kind::Chart => {
                let pad = 16.0;
                draw_text(&mut frame, "Chart".into(), Point::new(pad, pad), 24.0, fg);
                let x0 = pad + 48.0;
                let y0 = 64.0;
                let x1 = s.width - pad - 16.0;
                let y1 = s.height - pad - 32.0;
                let mut path = Path::new(|b| {
                    for i in 0..s.nodes {
                        let px = i as f32 / (s.nodes.max(2) - 1) as f32;
                        let py = (50.0 + ((i * 13) % 97) as f32 + (i % 7) as f32 * 3.0) / 160.0;
                        let p = Point::new(x0 + px * (x1 - x0), y1 - py * (y1 - y0));
                        if i == 0 {
                            b.move_to(p);
                        } else {
                            b.line_to(p);
                        }
                    }
                });
                frame.stroke(
                    &path,
                    Stroke {
                        color: Color::from_rgb(64.0 / 255.0, 140.0 / 255.0, 242.0 / 255.0),
                        width: 1.2,
                        ..Stroke::default()
                    },
                );
                draw_text(
                    &mut frame,
                    "0".into(),
                    Point::new(x0 - 18.0, y1 - 8.0),
                    13.0,
                    fg,
                );
                draw_text(
                    &mut frame,
                    "9999".into(),
                    Point::new(x1 - 34.0, y1 + 8.0),
                    13.0,
                    fg,
                );
                draw_text(
                    &mut frame,
                    "160".into(),
                    Point::new(4.0, y0 - 6.0),
                    13.0,
                    fg,
                );
            }
            Kind::Chat => {
                let pad = 16.0;
                let extent = 76.0;
                let body = 72.0;
                let viewport = (s.height - 150.0).max(120.0);
                let top = pad + 34.0 + 16.0;
                draw_text(
                    &mut frame,
                    "Messages".into(),
                    Point::new(pad, pad),
                    24.0,
                    fg,
                );
                let names = ["Ada", "Grace", "Linus", "Margaret", "Alan", "Barbara"];
                let start = ((s.offset_y / extent).floor() as isize - 4).max(0) as usize;
                let end = (start + (viewport / extent).ceil() as usize + 8).min(s.nodes);
                for i in start..end {
                    let y = top + i as f32 * extent - s.offset_y;
                    frame.fill_rectangle(
                        Point::new(pad, y),
                        Size::new(s.width - 2.0 * pad, body),
                        Color::from_rgb(26.0 / 255.0, 28.0 / 255.0, 36.0 / 255.0),
                    );
                    frame.fill_rectangle(
                        Point::new(pad + 16.0, y + 20.0),
                        Size::new(32.0, 32.0),
                        Color::from_rgb(56.0 / 255.0, 115.0 / 255.0, 217.0 / 255.0),
                    );
                    draw_text(
                        &mut frame,
                        names[i % 6].into(),
                        Point::new(pad + 60.0, y + 8.0),
                        14.0,
                        fg,
                    );
                    draw_text(
                        &mut frame,
                        "Deterministic virtualized message body for the chat benchmark scene."
                            .into(),
                        Point::new(pad + 60.0, y + 32.0),
                        14.0,
                        fg,
                    );
                }
            }
        }
        let dt = started.elapsed().as_micros() as u64;
        {
            let mut rec = self.rec.lock().unwrap();
            rec.frame_index += 1;
            if rec.frame_index > rec.warmup && rec.samples_us.len() < rec.frames {
                if rec.samples_us.is_empty() {
                    rec.startup_ms = PROCESS_START
                        .get()
                        .map(|t| t.elapsed().as_secs_f64() * 1000.0)
                        .unwrap_or(0.0);
                }
                rec.samples_us.push(dt);
            }
            if rec.samples_us.len() >= rec.frames && !rec.done {
                write_record(&mut rec);
                drop(rec);
                std::process::exit(0);
            }
        }
        vec![frame.into_geometry()]
    }
}

impl iced::Application for App {
    type Executor = iced::executor::Default;
    type Message = Message;
    type Theme = Theme;
    type Flags = ();

    fn new(_flags: Self::Flags) -> (Self, Command<Message>) {
        let (scene, out) = parse_args();
        let rec = Arc::new(Mutex::new(Recorder {
            out,
            scene_name: scene.name.clone(),
            warmup: scene.warmup,
            frames: scene.frames,
            samples_us: Vec::new(),
            frame_index: 0,
            startup_ms: 0.0,
            done: false,
        }));
        (App { scene, rec }, Command::none())
    }

    fn title(&self) -> String {
        "ui_compare_iced".into()
    }

    fn update(&mut self, message: Message) -> Command<Message> {
        match message {
            Message::Tick => {
                self.scene.offset_y = (self.scene.offset_y - self.scene.velocity * 0.016).max(0.0);
                Command::none()
            }
        }
    }

    fn view(&self) -> Element<'_, Message> {
        Canvas::new(SceneCanvas {
            scene: self.scene.clone(),
            rec: self.rec.clone(),
        })
        .width(Length::Fill)
        .height(Length::Fill)
        .into()
    }

    fn subscription(&self) -> Subscription<Message> {
        iced::time::every(Duration::from_millis(1)).map(|_| Message::Tick)
    }
}

fn main() -> iced::Result {
    PROCESS_START.get_or_init(Instant::now);
    let (scene, out) = parse_args();
    if out.is_empty() {
        eprintln!("ui_compare_iced: --out is required");
        std::process::exit(2);
    }
    App::run(Settings {
        window: iced::window::Settings {
            size: Size::new(scene.width, scene.height),
            ..Default::default()
        },
        ..Default::default()
    })
}
