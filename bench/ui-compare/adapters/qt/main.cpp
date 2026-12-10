// P6.7 Qt comparison adapter.
//
// Real Qt painting into an offscreen QImage with QT_QPA_PLATFORM=offscreen.
// It measures the paint/raster pass, not a compositor present. No data is
// synthesised: every number below comes from this process on this host.
#include <QGuiApplication>
#include <QImage>
#include <QElapsedTimer>
#include <QFont>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QPainterPath>
#include <QStringList>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

enum class SceneKind { Static, List, Chart, Chat };

struct Scene {
    SceneKind kind = SceneKind::Static;
    int width = 1920;
    int height = 1080;
    int nodes = 1000;
    double rowHeight = 0;
    int fontPx = 0;
    bool text = false;
    double velocity = 0;
    int frames = 20;
    int warmup = 5;
    unsigned seed = 1;
    double offsetY = 0;
    QString name = "static-1k";
};

static long long rssKb() {
    FILE *f = fopen("/proc/self/status", "r");
    if (!f) return -1;
    char line[256];
    long long kb = -1;
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "VmRSS:", 6) == 0) {
            sscanf(line + 6, "%lld", &kb);
            break;
        }
    }
    fclose(f);
    return kb;
}

static void setColor(QPainter &p, int which) {
    switch (which % 4) {
        case 0: p.setBrush(QColor(41, 43, 51)); break;
        case 1: p.setBrush(QColor(31, 33, 38)); break;
        case 2: p.setBrush(QColor(36, 64, 112)); break;
        default: p.setBrush(QColor(26, 26, 31)); break;
    }
    p.setPen(QPen(QColor(71, 77, 92), 1.0));
}

static void drawText(QPainter &p, const QString &text, double x, double y, int px, bool bold) {
    QFont f("Sans");
    f.setPixelSize(px);
    f.setBold(bold);
    p.setFont(f);
    p.setPen(QColor(224, 227, 235));
    p.drawText(QPointF(x, y + px), text);
}

static void drawScene(QPainter &p, Scene &s) {
    p.fillRect(QRectF(0, 0, s.width, s.height), QColor(14, 15, 18));
    p.setRenderHint(QPainter::Antialiasing, true);

    if (s.kind == SceneKind::Static) {
        const double pad = 16, gap = 4, cw = 48, ch = 24;
        double x = pad, y = pad;
        for (int i = 0; i < s.nodes; i++) {
            if (x + cw > s.width - pad) { x = pad; y += ch + gap; }
            setColor(p, i);
            p.drawRoundedRect(QRectF(x, y, cw, ch), 4, 4);
            x += cw + gap;
        }
        return;
    }

    if (s.kind == SceneKind::List) {
        const double pad = 16, header = 32, rowH = s.rowHeight > 0 ? s.rowHeight : 28;
        const double viewport = std::max(120.0, s.height - 96.0);
        const double top = pad + header + 8;
        p.fillRect(QRectF(pad, pad, s.width - 2 * pad, header), QColor(26, 28, 36));
        drawText(p, "Release            Service     Status     Latency", pad + 8, pad + 7, 13, true);
        p.save();
        p.setClipRect(QRectF(pad, top, s.width - 2 * pad, viewport));
        int start = std::max(0, int(std::floor(s.offsetY / rowH)) - 4);
        int end = std::min(s.nodes, start + int(std::ceil(viewport / rowH)) + 8);
        for (int i = start; i < end; i++) {
            double y = top + i * rowH - s.offsetY;
            p.fillRect(QRectF(pad, y, s.width - 2 * pad, rowH),
                       (i & 1) ? QColor(23, 25, 32) : QColor(27, 29, 37));
            drawText(p, QString("v2026.12.%1").arg(i), pad + 8, y + 5, 13, false);
            drawText(p, "api", pad + 268, y + 5, 13, false);
            drawText(p, "Healthy", pad + 468, y + 5, 13, false);
            drawText(p, QString("%1 ms").arg(42 + (i % 17)), pad + 648, y + 5, 13, false);
        }
        p.restore();
        return;
    }

    if (s.kind == SceneKind::Chart) {
        const double pad = 16;
        drawText(p, "Chart", pad, pad, 24, true);
        double x0 = pad + 48, y0 = 64, x1 = s.width - pad - 16, y1 = s.height - pad - 32;
        p.setPen(QPen(QColor(46, 51, 64), 1));
        p.setBrush(Qt::NoBrush);
        p.drawRect(QRectF(x0, y0, x1 - x0, y1 - y0));
        QPainterPath path;
        for (int i = 0; i < s.nodes; i++) {
            double px = double(i) / double(s.nodes > 1 ? s.nodes - 1 : 1);
            double py = (50.0 + double((i * 13) % 97) + double(i % 7) * 3.0) / 160.0;
            double x = x0 + px * (x1 - x0);
            double y = y1 - py * (y1 - y0);
            if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
        }
        p.setPen(QPen(QColor(64, 140, 242), 1.2));
        p.drawPath(path);
        drawText(p, "0", x0 - 18, y1 - 8, 13, false);
        drawText(p, "9999", x1 - 34, y1 + 8, 13, false);
        drawText(p, "160", 4, y0 - 6, 13, false);
        return;
    }

    const double pad = 16, gap = 16, extent = 76, body = 72;
    const double viewport = std::max(120.0, s.height - 150.0);
    const double top = pad + 34 + gap;
    drawText(p, "Messages", pad, pad, 24, true);
    p.save();
    p.setClipRect(QRectF(pad, top, s.width - 2 * pad, viewport));
    static const char *names[] = {"Ada", "Grace", "Linus", "Margaret", "Alan", "Barbara"};
    int start = std::max(0, int(std::floor(s.offsetY / extent)) - 4);
    int end = std::min(s.nodes, start + int(std::ceil(viewport / extent)) + 8);
    for (int i = start; i < end; i++) {
        double y = top + i * extent - s.offsetY;
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(26, 28, 36));
        p.drawRoundedRect(QRectF(pad, y, s.width - 2 * pad, body), 8, 8);
        p.setBrush(QColor(56, 115, 217));
        p.drawEllipse(QPointF(pad + 32, y + 36), 16, 16);
        drawText(p, names[i % 6], pad + 60, y + 8, 14, true);
        drawText(p, "Deterministic virtualized message body for the chat benchmark scene.",
                 pad + 60, y + 32, 14, false);
    }
    p.restore();
}

static void parseArgs(const QStringList &args, Scene &s, QString &out) {
    for (int i = 1; i < args.size(); i++) {
        const QString &a = args[i];
        auto next = [&](const char *name) -> QString {
            if (a == name && i + 1 < args.size()) return args[++i];
            return QString();
        };
        if (a == "--scenario") s.name = next("--scenario");
        else if (a == "--width") s.width = next("--width").toInt();
        else if (a == "--height") s.height = next("--height").toInt();
        else if (a == "--nodes") s.nodes = next("--nodes").toInt();
        else if (a == "--row-height") s.rowHeight = next("--row-height").toDouble();
        else if (a == "--font-px") s.fontPx = next("--font-px").toInt();
        else if (a == "--text") s.text = next("--text").toInt() != 0;
        else if (a == "--velocity") s.velocity = next("--velocity").toDouble();
        else if (a == "--frames") s.frames = next("--frames").toInt();
        else if (a == "--warmup") s.warmup = next("--warmup").toInt();
        else if (a == "--seed") s.seed = next("--seed").toUInt();
        else if (a == "--out") out = next("--out");
    }
    if (s.name == "list-100k") s.kind = SceneKind::List;
    else if (s.name == "chart-10k") s.kind = SceneKind::Chart;
    else if (s.name == "chat-10k") s.kind = SceneKind::Chat;
    else s.kind = SceneKind::Static;
}

static QJsonObject stats(const QVector<double> &raw) {
    QVector<double> v = raw;
    std::sort(v.begin(), v.end());
    auto pct = [&](double p) {
        int n = v.size();
        int rank = int((p / 100.0) * n + 0.999999999);
        rank = std::max(1, std::min(n, rank));
        return v[rank - 1];
    };
    double sum = 0;
    for (double x : v) sum += x;
    QJsonObject o;
    o["samples"] = v.size();
    o["p50"] = n ? pct(50) : 0;
    o["p95"] = n ? pct(95) : 0;
    o["p99"] = n ? pct(99) : 0;
    o["max"] = n ? v.last() : 0;
    o["mean"] = n ? sum / n : 0;
    return o;
}

int main(int argc, char **argv) {
    qputenv("QT_QPA_PLATFORM", QByteArray("offscreen"));
    QElapsedTimer total;
    total.start();
    QGuiApplication app(argc, argv);
    Scene s;
    QString out;
    parseArgs(app.arguments(), s, out);
    if (out.isEmpty()) {
        fprintf(stderr, "ui_compare_qt: --out is required\n");
        return 2;
    }

    QImage image(s.width, s.height, QImage::Format_ARGB32_Premultiplied);
    if (image.isNull()) {
        fprintf(stderr, "ui_compare_qt: cannot allocate %dx%d QImage\n", s.width, s.height);
        return 2;
    }
    QPainter painter(&image);
    QVector<double> samples;
    samples.reserve(s.frames);
    double startupMs = -1;
    for (int f = 0; f < s.warmup + s.frames; f++) {
        if (s.velocity != 0.0) {
            s.offsetY -= s.velocity * 0.016;
            if (s.offsetY < 0) s.offsetY = 0;
        }
        QElapsedTimer frame;
        frame.start();
        drawScene(painter, s);
        image.bits();  // touch the raster backing store
        double us = double(frame.nsecsElapsed()) / 1000.0;
        if (f == 0) startupMs = double(total.nsecsElapsed()) / 1e6;
        if (f >= s.warmup) samples.append(us);
    }
    painter.end();

    QJsonObject root;
    root["schema"] = 1;
    root["toolkit"] = QStringLiteral("qt");
    root["toolkit_version"] = QString("Qt %1").arg(QT_VERSION_STR);
    root["scenario"] = s.name;
    root["status"] = QStringLiteral("ok");
    root["warmup_frames"] = s.warmup;
    root["frames"] = samples.size();
    QJsonArray arr;
    for (double v : samples) arr.append(v);
    root["samples_us"] = arr;
    root["frame_us"] = stats(samples);
    root["startup_ms"] = startupMs;
    const long long rss = rssKb();
    if (rss >= 0) {
        root["rss_kb"] = static_cast<int>(rss);
    } else {
        root["rss_kb"] = QJsonValue(QJsonValue::Null);
    }
    root["binary_bytes"] = QJsonValue::Null;
    root["notes"] = QJsonArray{QStringLiteral("Qt offscreen QImage/QPainter raster; no compositor present")};
    root["deviations"] = QJsonArray{
        QStringLiteral("static/list/chat shapes are QPainter primitives, not retained Qt widgets"),
        QStringLiteral("text uses the host Sans font, not the Chemical pinned test font")};
    QFile file(out);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        fprintf(stderr, "ui_compare_qt: cannot write %s\n", out.toUtf8().constData());
        return 2;
    }
    file.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    return 0;
}
