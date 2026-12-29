// svg_probe.rs —— 芝诺的龟工作台 · 纯 Rust 腿 SVG 探针（零外部 crate，零浏览器，零 Python/C++/Java）
// 用法：
//   svg-probe [--out 输出目录] <a.svg> [b.svg ...]   （也接受目录，扫一层 *.svg）
// 作用：
//   1) 解析 SVG XML：标签配对、根节点、viewBox/width/height
//   2) 解析 <style> 类选择器、内联 style、presentation 属性、transform、渐变首色近似
//   3) 形状：rect/circle/ellipse/line/polyline/polygon/path（M L H V C S Q T Z，含相对命令）
//   4) 自写扫描线光栅化 + 2x 超采样 + 自写 PNG 编码（zlib stored block）落盘 <stem>.png
//   5) 输出 SVG_PROBE_OK / SVG_PROBE_FAIL 与 SVG_PROBE_SUMMARY；任一件失败 exit 1
// 边界（写在前面，未支持即计入 notes，不冒充已支持）：
//   - 渐变只取第一个 stop 颜色（grad_approx 计数）
//   - clip-path / mask / filter / 文本 / 动画 / 外部资源未实现（clip_ignored 计数）
//   - stroke 用圆头线段近似（linecap butt/square 差异忽略）
//   - path 弧命令 A 未实现（遇到即记 unsupported 并跳过该段）
//   - opacity 组语义以逐元素相乘近似

use std::collections::HashMap;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};

// ───────────────────────── XML ─────────────────────────

#[derive(Clone, Debug)]
struct Node {
    name: String,
    attrs: Vec<(String, String)>,
    children: Vec<Node>,
    text: String,
}

impl Node {
    fn attr(&self, k: &str) -> Option<&str> {
        self.attrs
            .iter()
            .find(|(n, _)| n.eq_ignore_ascii_case(k))
            .map(|(_, v)| v.as_str())
    }
    fn is(&self, k: &str) -> bool {
        self.name.eq_ignore_ascii_case(k)
    }
}

fn decode_entities(s: &str) -> String {
    let mut out = String::new();
    let mut rest = s;
    while let Some(p) = rest.find('&') {
        out.push_str(&rest[..p]);
        rest = &rest[p + 1..];
        if let Some(semi) = rest.find(';') {
            let ent = &rest[..semi];
            let rep: String = match ent {
                "amp" => "&".to_string(),
                "lt" => "<".to_string(),
                "gt" => ">".to_string(),
                "quot" => "\"".to_string(),
                "apos" => "'".to_string(),
                _ => {
                    if let Some(hex) = ent.strip_prefix("#x").or_else(|| ent.strip_prefix("#X")) {
                        u32::from_str_radix(hex, 16)
                            .ok()
                            .and_then(char::from_u32)
                            .map(|c| c.to_string())
                            .unwrap_or_else(|| format!("&{};", ent))
                    } else if let Some(dec) = ent.strip_prefix('#') {
                        dec.parse::<u32>()
                            .ok()
                            .and_then(char::from_u32)
                            .map(|c| c.to_string())
                            .unwrap_or_else(|| format!("&{};", ent))
                    } else {
                        format!("&{};", ent)
                    }
                }
            };
            out.push_str(&rep);
            rest = &rest[semi + 1..];
        } else {
            out.push('&');
        }
    }
    out.push_str(rest);
    out
}

fn parse_xml(src: &str) -> Result<Node, String> {
    let s = src.trim_start_matches('\u{feff}');
    let b = s.as_bytes();
    let mut i = 0usize;
    let mut stack: Vec<Node> = Vec::new();
    let mut roots: Vec<Node> = Vec::new();

    while i < b.len() {
        let lt = match s[i..].find('<') {
            Some(p) => {
                let pos = i + p;
                if pos > i {
                    if let Some(top) = stack.last_mut() {
                        top.text.push_str(&s[i..pos]);
                    }
                }
                pos
            }
            None => {
                if let Some(top) = stack.last_mut() {
                    top.text.push_str(&s[i..]);
                }
                break;
            }
        };
        if s[lt..].starts_with("<!--") {
            let end = s[lt + 4..]
                .find("-->")
                .ok_or_else(|| format!("注释未闭合 @{}", lt))?
                + lt
                + 4;
            i = end + 3;
            continue;
        }
        if s[lt..].starts_with("<![CDATA[") {
            let end = s[lt + 9..]
                .find("]]>")
                .ok_or_else(|| format!("CDATA 未闭合 @{}", lt))?
                + lt
                + 9;
            if let Some(top) = stack.last_mut() {
                top.text.push_str(&s[lt + 9..end]);
            }
            i = end + 3;
            continue;
        }
        if s[lt..].starts_with("<?") {
            let end = s[lt + 2..]
                .find("?>")
                .ok_or_else(|| format!("处理指令未闭合 @{}", lt))?
                + lt
                + 2;
            i = end + 2;
            continue;
        }
        if s[lt..].starts_with("<!") {
            let end = s[lt + 2..]
                .find('>')
                .ok_or_else(|| format!("声明未闭合 @{}", lt))?
                + lt
                + 2;
            i = end + 1;
            continue;
        }
        if s[lt..].starts_with("</") {
            let end = s[lt + 2..]
                .find('>')
                .ok_or_else(|| format!("闭合标签未结束 @{}", lt))?
                + lt
                + 2;
            let name = s[lt + 2..end].trim().to_string();
            let node = stack
                .pop()
                .ok_or_else(|| format!("多余闭合标签 </{}>", name))?;
            if !node.name.eq_ignore_ascii_case(&name) {
                return Err(format!("标签不配对：<{}> 与 </{}>", node.name, name));
            }
            if let Some(parent) = stack.last_mut() {
                parent.children.push(node);
            } else {
                roots.push(node);
            }
            i = end + 1;
            continue;
        }
        // 起始标签
        let mut j = lt + 1;
        let ns = j;
        while j < b.len() && !b[j].is_ascii_whitespace() && b[j] != b'>' && b[j] != b'/' {
            j += 1;
        }
        if j == ns {
            return Err(format!("空标签名 @{}", lt));
        }
        let name = s[ns..j].to_string();
        let mut attrs: Vec<(String, String)> = Vec::new();
        let mut self_close = false;
        loop {
            while j < b.len() && b[j].is_ascii_whitespace() {
                j += 1;
            }
            if j >= b.len() {
                return Err(format!("起始标签 <{}> 未结束", name));
            }
            if b[j] == b'>' {
                j += 1;
                break;
            }
            if b[j] == b'/' {
                j += 1;
                if j < b.len() && b[j] == b'>' {
                    self_close = true;
                    j += 1;
                    break;
                }
                continue;
            }
            let ks = j;
            while j < b.len()
                && !b[j].is_ascii_whitespace()
                && b[j] != b'='
                && b[j] != b'>'
                && b[j] != b'/'
            {
                j += 1;
            }
            if j == ks {
                j += 1;
                continue;
            }
            let key = s[ks..j].to_string();
            while j < b.len() && b[j].is_ascii_whitespace() {
                j += 1;
            }
            if j < b.len() && b[j] == b'=' {
                j += 1;
                while j < b.len() && b[j].is_ascii_whitespace() {
                    j += 1;
                }
                if j < b.len() && (b[j] == b'"' || b[j] == b'\'') {
                    let q = b[j];
                    j += 1;
                    let vs = j;
                    while j < b.len() && b[j] != q {
                        j += 1;
                    }
                    if j >= b.len() {
                        return Err(format!("属性 {} 引号未闭合", key));
                    }
                    let raw = &s[vs..j];
                    j += 1;
                    attrs.push((key, decode_entities(raw)));
                } else {
                    let vs = j;
                    while j < b.len() && !b[j].is_ascii_whitespace() && b[j] != b'>' {
                        j += 1;
                    }
                    attrs.push((key, decode_entities(&s[vs..j])));
                }
            } else {
                attrs.push((key, String::new()));
            }
        }
        let node = Node {
            name,
            attrs,
            children: Vec::new(),
            text: String::new(),
        };
        if self_close {
            if let Some(parent) = stack.last_mut() {
                parent.children.push(node);
            } else {
                roots.push(node);
            }
        } else {
            stack.push(node);
        }
        i = j;
    }
    if let Some(n) = stack.last() {
        return Err(format!("标签 <{}> 未闭合", n.name));
    }
    roots
        .into_iter()
        .find(|n| n.is("svg"))
        .ok_or_else(|| "找不到 <svg> 根节点".to_string())
}

// ───────────────────────── CSS / 渐变 ─────────────────────────

type CssMap = HashMap<String, Vec<(String, String)>>;

fn parse_decls(d: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    for p in d.split(';') {
        let mut it = p.splitn(2, ':');
        let k = match it.next() {
            Some(k) => k.trim().to_ascii_lowercase(),
            None => continue,
        };
        let v = match it.next() {
            Some(v) => v.trim().to_string(),
            None => continue,
        };
        if !k.is_empty() && !v.is_empty() {
            out.push((k, v));
        }
    }
    out
}

fn parse_css(t: &str, map: &mut CssMap) {
    let mut s = t.to_string();
    loop {
        if let Some(a) = s.find("/*") {
            if let Some(rel) = s[a + 2..].find("*/") {
                s.replace_range(a..a + 2 + rel + 2, "");
                continue;
            }
        }
        break;
    }
    for block in s.split('}') {
        if let Some(brace) = block.find('{') {
            let sel = block[..brace].trim();
            let decls = parse_decls(&block[brace + 1..]);
            if decls.is_empty() {
                continue;
            }
            for part in sel.split(',') {
                let sp = part.trim();
                if let Some(cls) = sp.strip_prefix('.') {
                    if !cls.is_empty()
                        && cls
                            .chars()
                            .all(|c| c.is_alphanumeric() || c == '-' || c == '_')
                    {
                        map.entry(cls.to_string()).or_default().extend(decls.clone());
                    }
                }
            }
        }
    }
}

#[derive(Clone, Debug)]
struct GradientDef {
    stops: Vec<(f64, crate::Rgb)>,
    x1: f64,
    y1: f64,
    x2: f64,
    y2: f64,
}

#[derive(Clone, Debug)]
enum Paint {
    Solid(crate::Rgb),
    Gradient(GradientDef),
}

impl Paint {
    fn flat(&self) -> crate::Rgb {
        match self {
            Paint::Solid(c) => *c,
            Paint::Gradient(g) => g.stops.first().map(|s| s.1).unwrap_or(crate::Rgb {
                r: 0.6,
                g: 0.6,
                b: 0.6,
            }),
        }
    }
}

fn collect_stops(n: &Node, out: &mut Vec<(f64, crate::Rgb)>) {
    if n.is("stop") {
        let mut off = n.attr("offset").map(|s| s.trim().to_string());
        let mut col: Option<String> = n.attr("stop-color").map(|s| s.to_string());
        let mut op = 1.0f64;
        if let Some(st) = n.attr("style") {
            for (k, v) in parse_decls(st) {
                if k == "stop-color" {
                    col = Some(v);
                } else if k == "stop-opacity" {
                    op = first_num(&v).unwrap_or(1.0);
                } else if k == "offset" {
                    off = Some(v);
                }
            }
        }
        if let Some(o) = n.attr("stop-opacity").and_then(first_num) {
            op = o;
        }
        let offv = off
            .as_deref()
            .map(|s| {
                let t = s.trim();
                if let Some(p) = t.strip_suffix('%') {
                    first_num(p).unwrap_or(0.0) / 100.0
                } else {
                    first_num(t).unwrap_or(0.0)
                }
            })
            .unwrap_or(0.0);
        if let Some(c) = col {
            let mut unk = Vec::new();
            if let Some(mut rgb) = parse_plain_color(&c, &mut unk) {
                rgb.r *= op as f32;
                rgb.g *= op as f32;
                rgb.b *= op as f32;
                out.push((offv.clamp(0.0, 1.0), rgb));
            }
        }
        return;
    }
    for c in &n.children {
        collect_stops(c, out);
    }
}

fn grad_coord(n: &Node, key: &str, def: f64) -> f64 {
    match n.attr(key) {
        Some(s) => {
            let t = s.trim();
            if let Some(p) = t.strip_suffix('%') {
                first_num(p).unwrap_or(def * 100.0) / 100.0
            } else {
                first_num(t).unwrap_or(def)
            }
        }
        None => def,
    }
}

fn collect_defs(
    n: &Node,
    css: &mut CssMap,
    grads: &mut HashMap<String, GradientDef>,
    clips: &mut HashMap<String, Node>,
) {
    if n.is("style") {
        parse_css(&n.text, css);
    }
    if n.is("clipPath") {
        if let Some(id) = n.attr("id") {
            clips.insert(id.to_string(), n.clone());
        }
    }
    if n.is("linearGradient") || n.is("radialGradient") {
        if let Some(id) = n.attr("id") {
            let mut stops: Vec<(f64, crate::Rgb)> = Vec::new();
            collect_stops(n, &mut stops);
            if !stops.is_empty() {
                let (x1, y1, x2, y2) = if n.is("radialGradient") {
                    (0.0, 0.0, 1.0, 0.0)
                } else {
                    (
                        grad_coord(n, "x1", 0.0),
                        grad_coord(n, "y1", 0.0),
                        grad_coord(n, "x2", 1.0),
                        grad_coord(n, "y2", 0.0),
                    )
                };
                grads.insert(
                    id.to_string(),
                    GradientDef {
                        stops,
                        x1,
                        y1,
                        x2,
                        y2,
                    },
                );
            }
        }
    }
    for c in &n.children {
        collect_defs(c, css, grads, clips);
    }
}

// ───────────────────────── 数字 / 颜色 ─────────────────────────

fn parse_nums(s: &str) -> Vec<f64> {
    let mut v = Vec::new();
    let b = s.as_bytes();
    let mut i = 0;
    while i < b.len() {
        while i < b.len()
            && !(b[i].is_ascii_digit() || b[i] == b'-' || b[i] == b'+' || b[i] == b'.')
        {
            i += 1;
        }
        if i >= b.len() {
            break;
        }
        let st = i;
        if b[i] == b'-' || b[i] == b'+' {
            i += 1;
        }
        let mut dot = false;
        let mut any = false;
        while i < b.len() && (b[i].is_ascii_digit() || (b[i] == b'.' && !dot)) {
            if b[i] == b'.' {
                dot = true;
            }
            i += 1;
            any = true;
        }
        if i < b.len() && (b[i] == b'e' || b[i] == b'E') {
            let save = i;
            i += 1;
            if i < b.len() && (b[i] == b'-' || b[i] == b'+') {
                i += 1;
            }
            let ds = i;
            while i < b.len() && b[i].is_ascii_digit() {
                i += 1;
            }
            if i == ds {
                i = save;
            }
        }
        if !any {
            i = st + 1;
            continue;
        }
        if let Ok(x) = s[st..i].parse::<f64>() {
            v.push(x);
        }
    }
    v
}

fn first_num(s: &str) -> Option<f64> {
    parse_nums(s).into_iter().next()
}

fn fattr(node: &Node, key: &str, default: f64) -> f64 {
    node.attr(key).and_then(first_num).unwrap_or(default)
}

#[derive(Clone, Copy, Debug)]
struct Rgb {
    r: f32,
    g: f32,
    b: f32,
}

fn parse_plain_color(t: &str, unknown: &mut Vec<String>) -> Option<Rgb> {
    let s = t.trim();
    if s.is_empty() {
        return None;
    }
    if let Some(h) = s.strip_prefix('#') {
        let hex: String = h.trim().chars().filter(|c| c.is_ascii_hexdigit()).collect();
        let byte = |x: &str| u8::from_str_radix(x, 16).ok().map(|v| v as f32 / 255.0);
        if hex.len() == 3 {
            let r = hex[0..1].repeat(2);
            let g = hex[1..2].repeat(2);
            let b = hex[2..3].repeat(2);
            if let (Some(r), Some(g), Some(b)) = (byte(&r), byte(&g), byte(&b)) {
                return Some(Rgb { r, g, b });
            }
        } else if hex.len() >= 6 {
            if let (Some(r), Some(g), Some(b)) = (
                byte(&hex[0..2]),
                byte(&hex[2..4]),
                byte(&hex[4..6]),
            ) {
                return Some(Rgb { r, g, b });
            }
        }
    }
    let lower = s.to_ascii_lowercase();
    if lower.starts_with("rgb(") && lower.ends_with(')') {
        let nums = parse_nums(&lower[4..lower.len() - 1]);
        if nums.len() >= 3 {
            let conv = |x: f64| -> f32 {
                if lower.contains('%') {
                    (x / 100.0).clamp(0.0, 1.0) as f32
                } else {
                    (x / 255.0).clamp(0.0, 1.0) as f32
                }
            };
            return Some(Rgb {
                r: conv(nums[0]),
                g: conv(nums[1]),
                b: conv(nums[2]),
            });
        }
    }
    let v: Option<(f32, f32, f32)> = match lower.as_str() {
        "black" => Some((0.0, 0.0, 0.0)),
        "white" => Some((1.0, 1.0, 1.0)),
        "orange" => Some((1.0, 0.647, 0.0)),
        "brown" => Some((0.647, 0.165, 0.165)),
        "red" => Some((1.0, 0.0, 0.0)),
        "lime" => Some((0.0, 1.0, 0.0)),
        "green" => Some((0.0, 0.502, 0.0)),
        "blue" => Some((0.0, 0.0, 1.0)),
        "yellow" => Some((1.0, 1.0, 0.0)),
        "gray" | "grey" => Some((0.5, 0.5, 0.5)),
        "lightgray" | "lightgrey" => Some((0.827, 0.827, 0.827)),
        "darkgray" | "darkgrey" => Some((0.663, 0.663, 0.663)),
        "lightblue" => Some((0.678, 0.847, 0.902)),
        "skyblue" => Some((0.529, 0.808, 0.922)),
        "steelblue" => Some((0.275, 0.510, 0.706)),
        "purple" => Some((0.5, 0.0, 0.5)),
        "pink" => Some((1.0, 0.753, 0.796)),
        "gold" => Some((1.0, 0.843, 0.0)),
        "saddlebrown" => Some((0.545, 0.271, 0.075)),
        "tan" => Some((0.824, 0.706, 0.549)),
        "silver" => Some((0.753, 0.753, 0.753)),
        "maroon" => Some((0.502, 0.0, 0.0)),
        "navy" => Some((0.0, 0.0, 0.502)),
        "teal" => Some((0.0, 0.502, 0.502)),
        "aqua" | "cyan" => Some((0.0, 1.0, 1.0)),
        "magenta" | "fuchsia" => Some((1.0, 0.0, 1.0)),
        "olive" => Some((0.502, 0.502, 0.0)),
        "coral" => Some((1.0, 0.498, 0.314)),
        "salmon" => Some((0.980, 0.502, 0.447)),
        "ivory" => Some((1.0, 1.0, 0.941)),
        "beige" => Some((0.961, 0.961, 0.863)),
        "khaki" => Some((0.941, 0.902, 0.549)),
        "darkblue" => Some((0.0, 0.0, 0.545)),
        "darkgreen" => Some((0.0, 0.392, 0.0)),
        "darkred" => Some((0.545, 0.0, 0.0)),
        "darkorange" => Some((1.0, 0.549, 0.0)),
        "indigo" => Some((0.294, 0.0, 0.510)),
        "violet" => Some((0.933, 0.510, 0.933)),
        _ => None,
    };
    if let Some((r, g, b)) = v {
        return Some(Rgb { r, g, b });
    }
    unknown.push(s.to_string());
    Some(Rgb {
        r: 0.6,
        g: 0.6,
        b: 0.6,
    })
}

fn parse_paint(
    v: &str,
    grads: &HashMap<String, GradientDef>,
    stats: &mut Stats,
) -> Option<Paint> {
    let t = v.trim();
    if t.is_empty() {
        return None;
    }
    let low = t.to_ascii_lowercase();
    if low == "none" || low == "transparent" {
        return None;
    }
    if low == "currentcolor" {
        return Some(Paint::Solid(Rgb {
            r: 0.0,
            g: 0.0,
            b: 0.0,
        }));
    }
    if let Some(rest) = low.strip_prefix("url(") {
        if let Some(inner) = rest.strip_suffix(')') {
            let id = inner.trim().trim_matches('"').trim_matches('\'').trim_start_matches('#');
            if let Some(g) = grads.get(id) {
                if g.stops.len() >= 2 {
                    return Some(Paint::Gradient(g.clone()));
                }
                stats.grad_approx += 1;
                return Some(Paint::Solid(
                    g.stops.first().map(|s| s.1).unwrap_or(Rgb {
                        r: 0.6,
                        g: 0.6,
                        b: 0.6,
                    }),
                ));
            }
            stats
                .unknown_colors
                .push(format!("url(#{}) 未定义", id));
            return Some(Paint::Solid(Rgb {
                r: 0.6,
                g: 0.6,
                b: 0.6,
            }));
        }
    }
    parse_plain_color(t, &mut stats.unknown_colors).map(Paint::Solid)
}

// ───────────────────────── 仿射 ─────────────────────────

#[derive(Clone, Copy, Debug)]
struct Aff {
    a: f64,
    b: f64,
    c: f64,
    d: f64,
    e: f64,
    f: f64,
}

impl Aff {
    fn ident() -> Self {
        Aff {
            a: 1.0,
            b: 0.0,
            c: 0.0,
            d: 1.0,
            e: 0.0,
            f: 0.0,
        }
    }
    fn translate(x: f64, y: f64) -> Self {
        Aff {
            a: 1.0,
            b: 0.0,
            c: 0.0,
            d: 1.0,
            e: x,
            f: y,
        }
    }
    fn scale(x: f64, y: f64) -> Self {
        Aff {
            a: x,
            b: 0.0,
            c: 0.0,
            d: y,
            e: 0.0,
            f: 0.0,
        }
    }
    fn rotate(rad: f64) -> Self {
        let (s, c) = rad.sin_cos();
        Aff {
            a: c,
            b: s,
            c: -s,
            d: c,
            e: 0.0,
            f: 0.0,
        }
    }
    fn mul(&self, o: &Aff) -> Aff {
        Aff {
            a: self.a * o.a + self.c * o.b,
            b: self.b * o.a + self.d * o.b,
            c: self.a * o.c + self.c * o.d,
            d: self.b * o.c + self.d * o.d,
            e: self.a * o.e + self.c * o.f + self.e,
            f: self.b * o.e + self.d * o.f + self.f,
        }
    }
    fn apply(&self, p: (f64, f64)) -> (f64, f64) {
        (
            self.a * p.0 + self.c * p.1 + self.e,
            self.b * p.0 + self.d * p.1 + self.f,
        )
    }
}

fn parse_transform(s: &str) -> Aff {
    let mut m = Aff::ident();
    let b = s.as_bytes();
    let mut i = 0usize;
    while i < b.len() {
        while i < b.len() && !b[i].is_ascii_alphabetic() {
            i += 1;
        }
        if i >= b.len() {
            break;
        }
        let ns = i;
        while i < b.len() && b[i].is_ascii_alphabetic() {
            i += 1;
        }
        let name = &s[ns..i];
        while i < b.len() && b[i] != b'(' {
            i += 1;
        }
        if i >= b.len() {
            break;
        }
        i += 1;
        let ps = i;
        while i < b.len() && b[i] != b')' {
            i += 1;
        }
        let args = &s[ps..i.min(s.len())];
        if i < b.len() {
            i += 1;
        }
        let nums = parse_nums(args);
        let t = match name {
            "translate" => {
                let x = nums.get(0).copied().unwrap_or(0.0);
                let y = nums.get(1).copied().unwrap_or(0.0);
                Aff::translate(x, y)
            }
            "scale" => {
                let x = nums.get(0).copied().unwrap_or(1.0);
                let y = nums.get(1).copied().unwrap_or(x);
                Aff::scale(x, y)
            }
            "rotate" => {
                let a = nums.get(0).copied().unwrap_or(0.0).to_radians();
                if nums.len() >= 3 {
                    let cx = nums[1];
                    let cy = nums[2];
                    Aff::translate(cx, cy)
                        .mul(&Aff::rotate(a))
                        .mul(&Aff::translate(-cx, -cy))
                } else {
                    Aff::rotate(a)
                }
            }
            "matrix" => {
                if nums.len() >= 6 {
                    Aff {
                        a: nums[0],
                        b: nums[1],
                        c: nums[2],
                        d: nums[3],
                        e: nums[4],
                        f: nums[5],
                    }
                } else {
                    Aff::ident()
                }
            }
            "skewX" => {
                let a = nums.get(0).copied().unwrap_or(0.0).to_radians();
                Aff {
                    a: 1.0,
                    b: 0.0,
                    c: a.tan(),
                    d: 1.0,
                    e: 0.0,
                    f: 0.0,
                }
            }
            "skewY" => {
                let a = nums.get(0).copied().unwrap_or(0.0).to_radians();
                Aff {
                    a: 1.0,
                    b: a.tan(),
                    c: 0.0,
                    d: 1.0,
                    e: 0.0,
                    f: 0.0,
                }
            }
            _ => Aff::ident(),
        };
        m = m.mul(&t);
    }
    m
}

// ───────────────────────── 路径 ─────────────────────────

fn skip_sep(b: &[u8], i: &mut usize) {
    while *i < b.len() && (b[*i].is_ascii_whitespace() || b[*i] == b',') {
        *i += 1;
    }
}

fn has_num(b: &[u8], i: usize) -> bool {
    let mut j = i;
    skip_sep(b, &mut j);
    j < b.len()
        && (b[j].is_ascii_digit()
            || b[j] == b'-'
            || b[j] == b'+'
            || b[j] == b'.')
}

fn read_num(b: &[u8], i: &mut usize) -> Option<f64> {
    skip_sep(b, i);
    if *i >= b.len() {
        return None;
    }
    let st = *i;
    if b[*i] == b'-' || b[*i] == b'+' {
        *i += 1;
    }
    let mut dot = false;
    let mut any = false;
    while *i < b.len() && (b[*i].is_ascii_digit() || (b[*i] == b'.' && !dot)) {
        if b[*i] == b'.' {
            dot = true;
        }
        *i += 1;
        any = true;
    }
    if *i < b.len() && (b[*i] == b'e' || b[*i] == b'E') {
        let save = *i;
        *i += 1;
        if *i < b.len() && (b[*i] == b'-' || b[*i] == b'+') {
            *i += 1;
        }
        let ds = *i;
        while *i < b.len() && b[*i].is_ascii_digit() {
            *i += 1;
        }
        if *i == ds {
            *i = save;
        }
    }
    if !any {
        *i = st;
        return None;
    }
    std::str::from_utf8(&b[st..*i]).ok()?.parse::<f64>().ok()
}

fn flatten_cubic(
    p0: (f64, f64),
    c1: (f64, f64),
    c2: (f64, f64),
    p3: (f64, f64),
    n: usize,
    out: &mut Vec<(f64, f64)>,
) {
    for k in 1..=n {
        let t = k as f64 / n as f64;
        let u = 1.0 - t;
        let x = u * u * u * p0.0
            + 3.0 * u * u * t * c1.0
            + 3.0 * u * t * t * c2.0
            + t * t * t * p3.0;
        let y = u * u * u * p0.1
            + 3.0 * u * u * t * c1.1
            + 3.0 * u * t * t * c2.1
            + t * t * t * p3.1;
        out.push((x, y));
    }
}

fn flatten_quad(
    p0: (f64, f64),
    c: (f64, f64),
    p1: (f64, f64),
    n: usize,
    out: &mut Vec<(f64, f64)>,
) {
    for k in 1..=n {
        let t = k as f64 / n as f64;
        let u = 1.0 - t;
        let x = u * u * p0.0 + 2.0 * u * t * c.0 + t * t * p1.0;
        let y = u * u * p0.1 + 2.0 * u * t * c.1 + t * t * p1.1;
        out.push((x, y));
    }
}

fn parse_path(d: &str, stats: &mut Stats) -> Vec<Vec<(f64, f64)>> {
    let b = d.as_bytes();
    let mut i = 0usize;
    let mut subs: Vec<Vec<(f64, f64)>> = Vec::new();
    let mut sub: Vec<(f64, f64)> = Vec::new();
    let (mut cx, mut cy) = (0.0f64, 0.0f64);
    let (mut sx, mut sy) = (0.0f64, 0.0f64);
    let mut last_ctrl: Option<(f64, f64)> = None;
    let mut prev_cmd = ' ';
    let mut cmd = ' ';

    loop {
        skip_sep(b, &mut i);
        if i >= b.len() {
            break;
        }
        if b[i].is_ascii_alphabetic() {
            cmd = b[i] as char;
            i += 1;
            if !"MmLlHhVvCcSsQqTtZzAa".contains(cmd) {
                stats.unsupported.push(format!("path命令 {}", cmd));
                while i < b.len() && !b[i].is_ascii_alphabetic() {
                    i += 1;
                }
                cmd = ' ';
                continue;
            }
        } else if cmd == ' ' || cmd == 'Z' || cmd == 'z' {
            break;
        }

        match cmd {
            'M' | 'm' => {
                let rel = cmd == 'm';
                let mut first = true;
                while has_num(b, i) {
                    let x = match read_num(b, &mut i) {
                        Some(v) => v,
                        None => break,
                    };
                    let y = match read_num(b, &mut i) {
                        Some(v) => v,
                        None => break,
                    };
                    cx = if rel { cx + x } else { x };
                    cy = if rel { cy + y } else { y };
                    if first {
                        if !sub.is_empty() {
                            subs.push(std::mem::take(&mut sub));
                        }
                        sx = cx;
                        sy = cy;
                        sub.push((cx, cy));
                        first = false;
                    } else {
                        sub.push((cx, cy));
                    }
                    last_ctrl = None;
                    prev_cmd = cmd;
                }
                cmd = if rel { 'l' } else { 'L' };
            }
            'L' | 'l' => {
                let rel = cmd == 'l';
                while has_num(b, i) {
                    let x = match read_num(b, &mut i) {
                        Some(v) => v,
                        None => break,
                    };
                    let y = match read_num(b, &mut i) {
                        Some(v) => v,
                        None => break,
                    };
                    cx = if rel { cx + x } else { x };
                    cy = if rel { cy + y } else { y };
                    sub.push((cx, cy));
                    last_ctrl = None;
                    prev_cmd = cmd;
                }
            }
            'H' | 'h' => {
                let rel = cmd == 'h';
                while has_num(b, i) {
                    let x = match read_num(b, &mut i) {
                        Some(v) => v,
                        None => break,
                    };
                    cx = if rel { cx + x } else { x };
                    sub.push((cx, cy));
                    last_ctrl = None;
                    prev_cmd = cmd;
                }
            }
            'V' | 'v' => {
                let rel = cmd == 'v';
                while has_num(b, i) {
                    let y = match read_num(b, &mut i) {
                        Some(v) => v,
                        None => break,
                    };
                    cy = if rel { cy + y } else { y };
                    sub.push((cx, cy));
                    last_ctrl = None;
                    prev_cmd = cmd;
                }
            }
            'C' | 'c' => {
                let rel = cmd == 'c';
                while has_num(b, i) {
                    let (bx, by) = (cx, cy);
                    let mut nx = || read_num(b, &mut i).unwrap_or(0.0);
                    let x1 = nx();
                    let y1 = nx();
                    let x2 = nx();
                    let y2 = nx();
                    let x = nx();
                    let y = nx();
                    let (x1, y1) = if rel { (bx + x1, by + y1) } else { (x1, y1) };
                    let (x2, y2) = if rel { (bx + x2, by + y2) } else { (x2, y2) };
                    let (x, y) = if rel { (bx + x, by + y) } else { (x, y) };
                    flatten_cubic((bx, by), (x1, y1), (x2, y2), (x, y), 24, &mut sub);
                    cx = x;
                    cy = y;
                    last_ctrl = Some((x2, y2));
                    prev_cmd = cmd;
                }
            }
            'S' | 's' => {
                let rel = cmd == 's';
                while has_num(b, i) {
                    let (bx, by) = (cx, cy);
                    let mut rd = || read_num(b, &mut i).unwrap_or(0.0);
                    let x2 = rd();
                    let y2 = rd();
                    let x = rd();
                    let y = rd();
                    let (x2, y2) = if rel { (bx + x2, by + y2) } else { (x2, y2) };
                    let (x, y) = if rel { (bx + x, by + y) } else { (x, y) };
                    let c1 = if "CcSs".contains(prev_cmd) {
                        match last_ctrl {
                            Some((lx, ly)) => (2.0 * bx - lx, 2.0 * by - ly),
                            None => (bx, by),
                        }
                    } else {
                        (bx, by)
                    };
                    flatten_cubic((bx, by), c1, (x2, y2), (x, y), 24, &mut sub);
                    cx = x;
                    cy = y;
                    last_ctrl = Some((x2, y2));
                    prev_cmd = cmd;
                }
            }
            'Q' | 'q' => {
                let rel = cmd == 'q';
                while has_num(b, i) {
                    let (bx, by) = (cx, cy);
                    let qx = read_num(b, &mut i).unwrap_or(0.0);
                    let qy = read_num(b, &mut i).unwrap_or(0.0);
                    let x = read_num(b, &mut i).unwrap_or(0.0);
                    let y = read_num(b, &mut i).unwrap_or(0.0);
                    let (qx, qy) = if rel { (bx + qx, by + qy) } else { (qx, qy) };
                    let (x, y) = if rel { (bx + x, by + y) } else { (x, y) };
                    flatten_quad((bx, by), (qx, qy), (x, y), 16, &mut sub);
                    cx = x;
                    cy = y;
                    last_ctrl = Some((qx, qy));
                    prev_cmd = cmd;
                }
            }
            'T' | 't' => {
                let rel = cmd == 't';
                while has_num(b, i) {
                    let (bx, by) = (cx, cy);
                    let x = read_num(b, &mut i).unwrap_or(0.0);
                    let y = read_num(b, &mut i).unwrap_or(0.0);
                    let (x, y) = if rel { (bx + x, by + y) } else { (x, y) };
                    let q = if "QqTt".contains(prev_cmd) {
                        match last_ctrl {
                            Some((lx, ly)) => (2.0 * bx - lx, 2.0 * by - ly),
                            None => (bx, by),
                        }
                    } else {
                        (bx, by)
                    };
                    flatten_quad((bx, by), q, (x, y), 16, &mut sub);
                    cx = x;
                    cy = y;
                    last_ctrl = Some(q);
                    prev_cmd = cmd;
                }
            }
            'Z' | 'z' => {
                if !sub.is_empty() {
                    if let Some(&f) = sub.first() {
                        if sub.last() != Some(&f) {
                            sub.push(f);
                        }
                    }
                    subs.push(std::mem::take(&mut sub));
                }
                cx = sx;
                cy = sy;
                last_ctrl = None;
                prev_cmd = cmd;
                cmd = ' ';
            }
            'A' | 'a' => {
                if !stats.unsupported.iter().any(|x| x.contains("A(弧)")) {
                    stats.unsupported.push("path命令 A(弧)未实现".to_string());
                }
                while has_num(b, i) {
                    let _ = read_num(b, &mut i);
                }
                cmd = ' ';
            }
            _ => {
                i += 1;
                cmd = ' ';
            }
        }
    }
    if !sub.is_empty() {
        subs.push(sub);
    }
    subs
}

// ───────────────────────── 样式 ─────────────────────────

#[derive(Clone)]
struct Style {
    fill: Option<String>,
    stroke: Option<String>,
    stroke_width: f64,
    fill_rule_evenodd: bool,
    opacity: f32,
    linecap_round: bool,
}

impl Default for Style {
    fn default() -> Self {
        Style {
            fill: Some("black".to_string()),
            stroke: None,
            stroke_width: 1.0,
            fill_rule_evenodd: false,
            opacity: 1.0,
            linecap_round: false,
        }
    }
}

fn apply_decl(st: &mut Style, k: &str, v: &str, skip: &mut bool) {
    match k {
        "fill" => st.fill = Some(v.trim().to_string()),
        "stroke" => st.stroke = Some(v.trim().to_string()),
        "stroke-width" => {
            if let Some(n) = first_num(v) {
                st.stroke_width = n;
            }
        }
        "fill-rule" => st.fill_rule_evenodd = v.trim().eq_ignore_ascii_case("evenodd"),
        "stroke-linecap" => st.linecap_round = v.trim().eq_ignore_ascii_case("round"),
        "opacity" => {
            if let Some(n) = first_num(v) {
                st.opacity *= n.clamp(0.0, 1.0) as f32;
            }
        }
        "display" => {
            if v.trim().eq_ignore_ascii_case("none") {
                *skip = true;
            }
        }
        "visibility" => {
            if v.trim().eq_ignore_ascii_case("hidden") {
                *skip = true;
            }
        }
        _ => {}
    }
}

fn resolve_style(node: &Node, parent: &Style, css: &CssMap, stats: &mut Stats) -> (Style, bool) {
    let mut st = parent.clone();
    let mut skip = false;
    // 1) presentation 属性（最低）
    for (k, v) in &node.attrs {
        let kl = k.to_ascii_lowercase();
        match kl.as_str() {
            "fill" | "stroke" | "stroke-width" | "fill-rule" | "stroke-linecap" | "opacity"
            | "display" | "visibility" => apply_decl(&mut st, &kl, v, &mut skip),
            _ => {}
        }
    }
    // 2) class CSS
    if let Some(cls) = node.attr("class") {
        for c in cls.split_whitespace() {
            if let Some(ds) = css.get(c) {
                for (k, v) in ds {
                    apply_decl(&mut st, k, v, &mut skip);
                }
            }
        }
    }
    // 3) 内联 style（最高）
    if let Some(sty) = node.attr("style") {
        for (k, v) in parse_decls(sty) {
            apply_decl(&mut st, &k, &v, &mut skip);
        }
    }
    if node.attr("clip-path").is_some() || node.attr("mask").is_some() {
        stats.clip_ignored += 1;
    }
    (st, skip)
}

// ───────────────────────── 形状 → 子路径 ─────────────────────────

fn ellipse_poly(cx: f64, cy: f64, rx: f64, ry: f64, n: usize) -> Vec<(f64, f64)> {
    let mut pts = Vec::with_capacity(n + 1);
    for k in 0..=n {
        let a = std::f64::consts::TAU * k as f64 / n as f64;
        pts.push((cx + rx * a.cos(), cy + ry * a.sin()));
    }
    pts
}

fn shape_subpaths(node: &Node, stats: &mut Stats) -> Option<Vec<Vec<(f64, f64)>>> {
    let n = node.name.to_ascii_lowercase();
    match n.as_str() {
        "path" => {
            let d = node.attr("d")?;
            stats.paths += 1;
            Some(parse_path(d, stats))
        }
        "rect" => {
            let x = fattr(node, "x", 0.0);
            let y = fattr(node, "y", 0.0);
            let w = fattr(node, "width", 0.0);
            let h = fattr(node, "height", 0.0);
            if w <= 0.0 || h <= 0.0 {
                return None;
            }
            stats.rects += 1;
            let mut rx = fattr(node, "rx", 0.0);
            let mut ry = fattr(node, "ry", 0.0);
            if rx == 0.0 && ry > 0.0 {
                rx = ry;
            }
            if ry == 0.0 && rx > 0.0 {
                ry = rx;
            }
            rx = rx.min(w / 2.0);
            ry = ry.min(h / 2.0);
            if rx > 0.0 || ry > 0.0 {
                let mut pts = Vec::new();
                let corners = [
                    (x + rx, y + ry, 180.0),
                    (x + w - rx, y + ry, 270.0),
                    (x + w - rx, y + h - ry, 0.0),
                    (x + rx, y + h - ry, 90.0),
                ];
                for (cx, cy, a0) in corners {
                    for k in 0..=8 {
                        let a = (a0 + 90.0 * k as f64 / 8.0).to_radians();
                        pts.push((cx + rx * a.cos(), cy + ry * a.sin()));
                    }
                }
                pts.push(pts[0]);
                Some(vec![pts])
            } else {
                Some(vec![vec![
                    (x, y),
                    (x + w, y),
                    (x + w, y + h),
                    (x, y + h),
                    (x, y),
                ]])
            }
        }
        "circle" => {
            let cx = fattr(node, "cx", 0.0);
            let cy = fattr(node, "cy", 0.0);
            let r = fattr(node, "r", 0.0);
            if r <= 0.0 {
                return None;
            }
            stats.circles += 1;
            Some(vec![ellipse_poly(cx, cy, r, r, 96)])
        }
        "ellipse" => {
            let cx = fattr(node, "cx", 0.0);
            let cy = fattr(node, "cy", 0.0);
            let rx = fattr(node, "rx", 0.0);
            let ry = fattr(node, "ry", 0.0);
            if rx <= 0.0 || ry <= 0.0 {
                return None;
            }
            stats.ellipses += 1;
            Some(vec![ellipse_poly(cx, cy, rx, ry, 96)])
        }
        "line" => {
            let x1 = fattr(node, "x1", 0.0);
            let y1 = fattr(node, "y1", 0.0);
            let x2 = fattr(node, "x2", 0.0);
            let y2 = fattr(node, "y2", 0.0);
            stats.lines += 1;
            Some(vec![vec![(x1, y1), (x2, y2)]])
        }
        "polyline" | "polygon" => {
            let pts_s = node.attr("points")?;
            let nums = parse_nums(pts_s);
            let mut pts = Vec::new();
            let mut k = 0;
            while k + 1 < nums.len() {
                pts.push((nums[k], nums[k + 1]));
                k += 2;
            }
            if pts.len() < 2 {
                return None;
            }
            stats.polygons += 1;
            if n == "polygon" {
                pts.push(pts[0]);
            }
            Some(vec![pts])
        }
        _ => None,
    }
}

// ───────────────────────── 画布与光栅化 ─────────────────────────

struct Canvas {
    w: usize,
    h: usize,
    px: Vec<[f32; 3]>,
    clip: Option<Vec<bool>>,
}

impl Canvas {
    fn new(w: usize, h: usize) -> Self {
        Canvas {
            w,
            h,
            px: vec![[1.0, 1.0, 1.0]; w * h],
            clip: None,
        }
    }
    #[inline]
    fn blend(&mut self, x: i64, y: i64, c: Rgb, a: f32) {
        if x < 0 || y < 0 || x >= self.w as i64 || y >= self.h as i64 || a <= 0.0 {
            return;
        }
        if let Some(m) = &self.clip {
            if !m[y as usize * self.w + x as usize] {
                return;
            }
        }
        let p = &mut self.px[y as usize * self.w + x as usize];
        let inv = 1.0 - a;
        p[0] = p[0] * inv + c.r * a;
        p[1] = p[1] * inv + c.g * a;
        p[2] = p[2] * inv + c.b * a;
    }
}

fn fill_mask(subs: &[Vec<(f64, f64)>], w: usize, h: usize, evenodd: bool) -> Vec<bool> {
    let mut mask = vec![false; w * h];
    let mut edges: Vec<(f64, f64, f64, f64)> = Vec::new();
    let mut miny = f64::INFINITY;
    let mut maxy = f64::NEG_INFINITY;
    for sp in subs {
        if sp.len() < 3 {
            continue;
        }
        for pair in sp.windows(2) {
            let (x0, y0, x1, y1) = (pair[0].0, pair[0].1, pair[1].0, pair[1].1);
            if (y0 - y1).abs() < 1e-9 {
                continue;
            }
            edges.push((x0, y0, x1, y1));
            miny = miny.min(y0).min(y1);
            maxy = maxy.max(y0).max(y1);
        }
    }
    if edges.is_empty() {
        return mask;
    }
    let ys = (miny.floor() as i64).max(0);
    let ye = (maxy.ceil() as i64).min(h as i64);
    let mut xs: Vec<(f64, i32)> = Vec::new();
    for y in ys..ye {
        let sy = y as f64 + 0.5;
        xs.clear();
        for &(x0, y0, x1, y1) in &edges {
            if (y0 <= sy && sy < y1) || (y1 <= sy && sy < y0) {
                let t = (sy - y0) / (y1 - y0);
                let x = x0 + t * (x1 - x0);
                xs.push((x, if y1 > y0 { 1 } else { -1 }));
            }
        }
        if xs.len() < 2 {
            continue;
        }
        xs.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        let mark = |mask: &mut Vec<bool>, xa: f64, xb: f64| {
            if xb <= xa {
                return;
            }
            let x0 = ((xa - 0.5).ceil() as i64).max(0);
            let x1 = ((xb - 0.5).floor() as i64).min(w as i64 - 1);
            for x in x0..=x1 {
                mask[y as usize * w + x as usize] = true;
            }
        };
        if evenodd {
            let mut k = 0;
            while k + 1 < xs.len() {
                mark(&mut mask, xs[k].0, xs[k + 1].0);
                k += 2;
            }
        } else {
            let mut wind = 0;
            let mut start = 0.0;
            for &(x, dir) in &xs {
                let prev = wind;
                wind += dir;
                if prev == 0 && wind != 0 {
                    start = x;
                } else if prev != 0 && wind == 0 {
                    mark(&mut mask, start, x);
                }
            }
        }
    }
    mask
}

fn grad_color(g: &GradientDef, t: f64) -> Rgb {
    let t = t.clamp(0.0, 1.0);
    let st = &g.stops;
    if st.is_empty() {
        return Rgb {
            r: 0.6,
            g: 0.6,
            b: 0.6,
        };
    }
    if t <= st[0].0 {
        return st[0].1;
    }
    for i in 1..st.len() {
        if t <= st[i].0 {
            let a = st[i - 1];
            let b = st[i];
            let span = (b.0 - a.0).max(1e-9);
            let f = ((t - a.0) / span) as f32;
            return Rgb {
                r: a.1.r + (b.1.r - a.1.r) * f,
                g: a.1.g + (b.1.g - a.1.g) * f,
                b: a.1.b + (b.1.b - a.1.b) * f,
            };
        }
    }
    st[st.len() - 1].1
}

fn fill_subpaths(
    cv: &mut Canvas,
    subs: &[Vec<(f64, f64)>],
    paint: &Paint,
    evenodd: bool,
    opacity: f32,
) {
    let mut edges: Vec<(f64, f64, f64, f64)> = Vec::new();
    let mut miny = f64::INFINITY;
    let mut maxy = f64::NEG_INFINITY;
    let mut minx = f64::INFINITY;
    let mut maxx = f64::NEG_INFINITY;
    for sp in subs {
        if sp.len() < 3 {
            continue;
        }
        for pair in sp.windows(2) {
            let (x0, y0, x1, y1) = (pair[0].0, pair[0].1, pair[1].0, pair[1].1);
            minx = minx.min(x0).min(x1);
            maxx = maxx.max(x0).max(x1);
            if (y0 - y1).abs() < 1e-9 {
                continue;
            }
            edges.push((x0, y0, x1, y1));
            miny = miny.min(y0).min(y1);
            maxy = maxy.max(y0).max(y1);
        }
    }
    if edges.is_empty() {
        return;
    }
    let bbox = (minx, miny, maxx, maxy);
    let ys = (miny.floor() as i64).max(0);
    let ye = (maxy.ceil() as i64).min(cv.h as i64);
    let mut xs: Vec<(f64, i32)> = Vec::new();
    for y in ys..ye {
        let sy = y as f64 + 0.5;
        xs.clear();
        for &(x0, y0, x1, y1) in &edges {
            if (y0 <= sy && sy < y1) || (y1 <= sy && sy < y0) {
                let t = (sy - y0) / (y1 - y0);
                let x = x0 + t * (x1 - x0);
                xs.push((x, if y1 > y0 { 1 } else { -1 }));
            }
        }
        if xs.len() < 2 {
            continue;
        }
        xs.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        if evenodd {
            let mut k = 0;
            while k + 1 < xs.len() {
                let xa = xs[k].0;
                let xb = xs[k + 1].0;
                fill_span(cv, y, xa, xb, paint, bbox, opacity);
                k += 2;
            }
        } else {
            let mut wind = 0;
            let mut start = 0.0;
            for &(x, dir) in &xs {
                let prev = wind;
                wind += dir;
                if prev == 0 && wind != 0 {
                    start = x;
                } else if prev != 0 && wind == 0 {
                    fill_span(cv, y, start, x, paint, bbox, opacity);
                }
            }
        }
    }
}

#[inline]
fn fill_span(
    cv: &mut Canvas,
    y: i64,
    xa: f64,
    xb: f64,
    paint: &Paint,
    bbox: (f64, f64, f64, f64),
    opacity: f32,
) {
    if xb <= xa {
        return;
    }
    let x0 = ((xa - 0.5).ceil() as i64).max(0);
    let x1 = ((xb - 0.5).floor() as i64).min(cv.w as i64 - 1);
    match paint {
        Paint::Solid(color) => {
            for x in x0..=x1 {
                cv.blend(x, y, *color, opacity);
            }
        }
        Paint::Gradient(g) => {
            let dx = g.x2 - g.x1;
            let dy = g.y2 - g.y1;
            let den = dx * dx + dy * dy;
            if den < 1e-12 {
                let c = grad_color(g, 0.0);
                for x in x0..=x1 {
                    cv.blend(x, y, c, opacity);
                }
                return;
            }
            let bw = (bbox.2 - bbox.0).max(1e-6);
            let bh = (bbox.3 - bbox.1).max(1e-6);
            let ny = ((y as f64 + 0.5) - bbox.1) / bh;
            let base = (ny - g.y1) * dy;
            for x in x0..=x1 {
                let nx = ((x as f64 + 0.5) - bbox.0) / bw;
                let t = ((nx - g.x1) * dx + base) / den;
                let c = grad_color(g, t);
                cv.blend(x, y, c, opacity);
            }
        }
    }
}

fn stroke_subpaths(
    cv: &mut Canvas,
    subs: &[Vec<(f64, f64)>],
    width: f64,
    color: Rgb,
    opacity: f32,
) {
    let r = (width * 0.5).max(0.55);
    let r2 = r * r;
    for sp in subs {
        if sp.len() == 1 {
            let (px, py) = sp[0];
            let x0 = ((px - r).floor() as i64).max(0);
            let x1 = ((px + r).ceil() as i64).min(cv.w as i64 - 1);
            let y0 = ((py - r).floor() as i64).max(0);
            let y1 = ((py + r).ceil() as i64).min(cv.h as i64 - 1);
            for y in y0..=y1 {
                for x in x0..=x1 {
                    let dx = x as f64 + 0.5 - px;
                    let dy = y as f64 + 0.5 - py;
                    if dx * dx + dy * dy <= r2 {
                        cv.blend(x, y, color, opacity);
                    }
                }
            }
            continue;
        }
        for pair in sp.windows(2) {
            let (ax, ay, bx, by) = (pair[0].0, pair[0].1, pair[1].0, pair[1].1);
            let x0 = ((ax.min(bx) - r).floor() as i64).max(0);
            let x1 = ((ax.max(bx) + r).ceil() as i64).min(cv.w as i64 - 1);
            let y0 = ((ay.min(by) - r).floor() as i64).max(0);
            let y1 = ((ay.max(by) + r).ceil() as i64).min(cv.h as i64 - 1);
            let dx = bx - ax;
            let dy = by - ay;
            let len2 = dx * dx + dy * dy;
            if x0 > x1 || y0 > y1 {
                continue;
            }
            for y in y0..=y1 {
                let py = y as f64 + 0.5;
                for x in x0..=x1 {
                    let px = x as f64 + 0.5;
                    let (cx, cy) = if len2 > 1e-12 {
                        let t = (((px - ax) * dx + (py - ay) * dy) / len2).clamp(0.0, 1.0);
                        (ax + t * dx, ay + t * dy)
                    } else {
                        (ax, ay)
                    };
                    let ex = px - cx;
                    let ey = py - cy;
                    if ex * ex + ey * ey <= r2 {
                        cv.blend(x, y, color, opacity);
                    }
                }
            }
        }
    }
}

// ───────────────────────── 遍历绘制 ─────────────────────────

struct ShapeInfo {
    kind: String,
    bbox: (f64, f64, f64, f64), // 输出像素坐标
    fill_present: bool,
    closed: bool,
    long_segs: usize,
}

struct Stats {
    elements: usize,
    shapes: usize,
    paths: usize,
    circles: usize,
    ellipses: usize,
    rects: usize,
    lines: usize,
    polygons: usize,
    grad_approx: usize,
    clip_ignored: usize,
    unsafe_count: usize,
    shape_list: Vec<ShapeInfo>,
    unsupported: Vec<String>,
    unknown_colors: Vec<String>,
}

impl Stats {
    fn new() -> Self {
        Stats {
            elements: 0,
            shapes: 0,
            paths: 0,
            circles: 0,
            ellipses: 0,
            rects: 0,
            lines: 0,
            polygons: 0,
            grad_approx: 0,
            clip_ignored: 0,
            unsafe_count: 0,
            shape_list: Vec::new(),
            unsupported: Vec::new(),
            unknown_colors: Vec::new(),
        }
    }
}

struct Ctx<'a> {
    cv: Canvas,
    css: &'a CssMap,
    grads: &'a HashMap<String, GradientDef>,
    clips: &'a HashMap<String, Node>,
    stats: &'a mut Stats,
    view: Aff,       // 用户坐标 → 内部画布像素
    view_scale: f64, // 用户单位 → 内部像素的近似等比缩放（用于线宽）
    inner_w: usize,
    inner_h: usize,
}

fn draw_node(node: &Node, ctm: Aff, parent: &Style, ctx: &mut Ctx) {
    let n = node.name.to_ascii_lowercase();
    ctx.stats.elements += 1;

    // 安全扫描：脚本 / 事件属性 / 外链 href
    if n == "script" || n == "foreignobject" || n == "iframe" {
        ctx.stats.unsafe_count += 1;
    }
    for (k, v) in &node.attrs {
        let kl = k.to_ascii_lowercase();
        if kl.starts_with("on") && kl.len() > 2 {
            ctx.stats.unsafe_count += 1;
        }
        if (kl == "href" || kl == "xlink:href") && v.trim().to_ascii_lowercase().starts_with("http") {
            ctx.stats.unsafe_count += 1;
        }
        if v.to_ascii_lowercase().contains("javascript:") {
            ctx.stats.unsafe_count += 1;
        }
    }

    // 不参与绘制的定义/说明节点
    if n == "defs"
        || n == "style"
        || n == "title"
        || n == "desc"
        || n == "metadata"
        || n == "lineargradient"
        || n == "radialgradient"
        || n == "stop"
        || n == "clippath"
        || n == "mask"
        || n == "filter"
        || n == "script"
        || n == "text"
        || n == "tspan"
    {
        return;
    }

    let (st, skip) = resolve_style(node, parent, ctx.css, ctx.stats);
    if skip {
        return;
    }
    let local = parse_transform(node.attr("transform").unwrap_or(""));
    let ctm2 = ctm.mul(&local);

    // clip-path：按引用 clipPath 的子形状生成像素掩码并与现有裁剪求交
    let mut clip_attr: Option<String> = node.attr("clip-path").map(|s| s.to_string());
    if clip_attr.is_none() {
        if let Some(st) = node.attr("style") {
            for (k, v) in parse_decls(st) {
                if k == "clip-path" {
                    clip_attr = Some(v);
                }
            }
        }
    }
    let saved_clip = ctx.cv.clip.clone();
    let mut clip_applied = false;
    if let Some(cv_str) = &clip_attr {
        let low = cv_str.to_ascii_lowercase();
        if let Some(rest) = low.strip_prefix("url(") {
            if let Some(inner) = rest.strip_suffix(')') {
                let id = inner.trim().trim_matches('"').trim_matches('\'').trim_start_matches('#');
                if let Some(cn) = ctx.clips.get(id) {
                    let evenodd = cn.attr("clip-rule").map(|v| v == "evenodd").unwrap_or(false);
                    let mut acc = vec![false; ctx.cv.w * ctx.cv.h];
                    for ch in &cn.children {
                        let l2 = parse_transform(ch.attr("transform").unwrap_or(""));
                        let m = ctm2.mul(&l2);
                        if let Some(subs) = shape_subpaths(ch, ctx.stats) {
                            let mut dev = Vec::with_capacity(subs.len());
                            for sp in &subs {
                                let mut out = Vec::with_capacity(sp.len());
                                for &p in sp {
                                    let q = m.apply(p);
                                    out.push(ctx.view.apply(q));
                                }
                                dev.push(out);
                            }
                            let m_one = fill_mask(&dev, ctx.cv.w, ctx.cv.h, evenodd);
                            for (a, b) in acc.iter_mut().zip(m_one.iter()) {
                                *a = *a || *b;
                            }
                        }
                    }
                    if let Some(old) = &saved_clip {
                        for (a, b) in acc.iter_mut().zip(old.iter()) {
                            *a = *a && *b;
                        }
                    }
                    ctx.cv.clip = Some(acc);
                    clip_applied = true;
                } else {
                    ctx.stats.clip_ignored += 1;
                }
            }
        }
    }

    if n == "svg" || n == "g" || n == "a" {
        for c in &node.children {
            draw_node(c, ctm2, &st, ctx);
        }
        if clip_applied {
            ctx.cv.clip = saved_clip;
        }
        return;
    }

    if let Some(subs) = shape_subpaths(node, ctx.stats) {
        ctx.stats.shapes += 1;
        // 变换到内部画布坐标
        let mut dev: Vec<Vec<(f64, f64)>> = Vec::with_capacity(subs.len());
        for sp in &subs {
            let mut out = Vec::with_capacity(sp.len());
            for &p in sp {
                let q = ctm2.apply(p);
                let r = ctx.view.apply(q);
                out.push(r);
            }
            dev.push(out);
        }
        let det = (ctm2.a * ctm2.d - ctm2.b * ctm2.c).abs();
        let user_scale = det.sqrt();
        let fill_paint = st
            .fill
            .as_ref()
            .and_then(|f| parse_paint(f, ctx.grads, ctx.stats));
        let stroke_paint = st
            .stroke
            .as_ref()
            .and_then(|s| parse_paint(s, ctx.grads, ctx.stats));
        if let Some(p) = &fill_paint {
            fill_subpaths(&mut ctx.cv, &dev, p, st.fill_rule_evenodd, st.opacity);
        }
        if let Some(p) = &stroke_paint {
            let w = st.stroke_width * user_scale * ctx.view_scale;
            stroke_subpaths(&mut ctx.cv, &dev, w, p.flat(), st.opacity);
        }
        // 记录形状摘要，供 --judge 判据层使用
        let mut minx = f64::INFINITY;
        let mut miny = f64::INFINITY;
        let mut maxx = f64::NEG_INFINITY;
        let mut maxy = f64::NEG_INFINITY;
        for sp in &dev {
            for &(x, y) in sp {
                minx = minx.min(x);
                miny = miny.min(y);
                maxx = maxx.max(x);
                maxy = maxy.max(y);
            }
        }
        let ss = SS as f64;
        let closed = match n.as_str() {
            "circle" | "ellipse" | "rect" | "polygon" => true,
            "path" | "polyline" => subs.iter().any(|sp| {
                sp.len() >= 3
                    && (sp.first().unwrap().0 - sp.last().unwrap().0).abs() < 1e-6
                    && (sp.first().unwrap().1 - sp.last().unwrap().1).abs() < 1e-6
            }),
            _ => false,
        };
        let mut long_segs = 0usize;
        if matches!(n.as_str(), "line" | "path" | "polyline") && stroke_paint.is_some() {
            let thr = 0.10 * (ctx.inner_w.max(ctx.inner_h) as f64);
            for sp in &dev {
                for pair in sp.windows(2) {
                    let dx = pair[1].0 - pair[0].0;
                    let dy = pair[1].1 - pair[0].1;
                    if (dx * dx + dy * dy).sqrt() >= thr {
                        long_segs += 1;
                    }
                }
            }
        }
        ctx.stats.shape_list.push(ShapeInfo {
            kind: n.clone(),
            bbox: (minx / ss, miny / ss, maxx / ss, maxy / ss),
            fill_present: fill_paint.is_some(),
            closed,
            long_segs,
        });
    }
    if clip_applied {
        ctx.cv.clip = saved_clip;
    }
}

// ───────────────────────── PNG 编码 ─────────────────────────

fn crc32(data: &[u8]) -> u32 {
    let mut table = [0u32; 256];
    for i in 0..256u32 {
        let mut c = i;
        for _ in 0..8 {
            c = if c & 1 != 0 { 0xEDB8_8320 ^ (c >> 1) } else { c >> 1 };
        }
        table[i as usize] = c;
    }
    let mut c = 0xFFFF_FFFFu32;
    for &b in data {
        c = table[((c ^ b as u32) & 0xFF) as usize] ^ (c >> 8);
    }
    c ^ 0xFFFF_FFFF
}

fn adler32(data: &[u8]) -> u32 {
    let (mut a, mut b) = (1u32, 0u32);
    for &byte in data {
        a = (a + byte as u32) % 65521;
        b = (b + a) % 65521;
    }
    (b << 16) | a
}

fn png_chunk(out: &mut Vec<u8>, ty: &[u8; 4], data: &[u8]) {
    out.extend_from_slice(&(data.len() as u32).to_be_bytes());
    let mut buf = Vec::with_capacity(4 + data.len());
    buf.extend_from_slice(ty);
    buf.extend_from_slice(data);
    out.extend_from_slice(&buf);
    out.extend_from_slice(&crc32(&buf).to_be_bytes());
}

fn png_encode(w: u32, h: u32, rgb: &[u8]) -> Vec<u8> {
    let mut out = vec![137u8, 80, 78, 71, 13, 10, 26, 10];
    let mut ihdr = Vec::new();
    ihdr.extend_from_slice(&w.to_be_bytes());
    ihdr.extend_from_slice(&h.to_be_bytes());
    ihdr.extend_from_slice(&[8, 2, 0, 0, 0]);
    png_chunk(&mut out, b"IHDR", &ihdr);

    let w3 = w as usize * 3;
    let mut raw = Vec::with_capacity((w3 + 1) * h as usize);
    for y in 0..h as usize {
        raw.push(0u8);
        raw.extend_from_slice(&rgb[y * w3..(y + 1) * w3]);
    }
    let mut z: Vec<u8> = vec![0x78, 0x01];
    let mut pos = 0usize;
    while pos < raw.len() {
        let n = (raw.len() - pos).min(65535);
        let last = pos + n == raw.len();
        z.push(if last { 1 } else { 0 });
        z.extend_from_slice(&(n as u16).to_le_bytes());
        z.extend_from_slice(&(!(n as u16)).to_le_bytes());
        z.extend_from_slice(&raw[pos..pos + n]);
        pos += n;
    }
    z.extend_from_slice(&adler32(&raw).to_be_bytes());
    png_chunk(&mut out, b"IDAT", &z);
    png_chunk(&mut out, b"IEND", &[]);
    out
}

// ───────────────────────── 判据层（--judge） ─────────────────────────
// 8 = 2³ 项机器判据（只看“有没有画出来”，不判审美）：
//   legal / render / wheels / frame / body / warm / head_eye / layout
// 层级：8/8=PASS，6~7=WARN，≤5 或 legal/render 失败=FAIL。

struct JudgeResult {
    score: usize,
    total: usize,
    checks: [bool; 8],
    details: String,
    tier: &'static str,
    failed: Vec<&'static str>,
}

fn judge_svg(stats: &Stats, rgb: &[u8], w: usize, h: usize, ink_ratio: f64) -> JudgeResult {
    let names = [
        "legal", "render", "wheels", "frame", "body", "warm", "head_eye", "layout",
    ];
    let c1 = stats.unsafe_count == 0 && stats.shapes > 0;
    let c2 = ink_ratio >= 0.002 && ink_ratio <= 0.9999;

    let shapes = &stats.shape_list;
    let wf = w as f64;
    let hf = h as f64;

    // 轮子候选：圆/椭圆（或闭合同等方圆路径），在下半部，直径 ≥ 5% 画布宽
    let mut cand: Vec<(usize, f64, f64, f64)> = Vec::new();
    for (si, s) in shapes.iter().enumerate() {
        let bw = s.bbox.2 - s.bbox.0;
        let bh = s.bbox.3 - s.bbox.1;
        if bw <= 0.0 || bh <= 0.0 {
            continue;
        }
        let cx = (s.bbox.0 + s.bbox.2) * 0.5;
        let cy = (s.bbox.1 + s.bbox.3) * 0.5;
        let d = bw.max(bh);
        let is_round = s.kind == "circle" || s.kind == "ellipse";
        let is_round_path = s.closed && s.kind == "path" && bw / bh >= 0.75 && bw / bh <= 1.33;
        if !(is_round || is_round_path) {
            continue;
        }
        if is_round && (bw / bh < 0.55 || bw / bh > 1.82) {
            continue;
        }
        if d < 0.05 * wf {
            continue;
        }
        if cy < 0.45 * hf {
            continue;
        }
        if s.bbox.2 <= 0.0 || s.bbox.0 >= wf {
            continue;
        }
        cand.push((si, cx, cy, d));
    }
    // (idx_a, idx_b, mincx, maxcx, cy, d_avg)
    let mut wheels: Option<(usize, usize, f64, f64, f64, f64)> = None;
    let mut best_dx = 0.0f64;
    for a in 0..cand.len() {
        for b in (a + 1)..cand.len() {
            let (ia, ax, ay, ad) = cand[a];
            let (ib, bx, by, bd) = cand[b];
            let dx = (ax - bx).abs();
            let dy = (ay - by).abs();
            let ratio = ad / bd;
            if ratio < 0.5 || ratio > 2.0 {
                continue;
            }
            if dy > 0.08 * hf {
                continue;
            }
            let d_avg = (ad + bd) * 0.5;
            if dx < 0.12 * wf || dx < 0.95 * d_avg {
                continue;
            }
            if dx > best_dx {
                best_dx = dx;
                wheels = Some((ia, ib, ax.min(bx), ax.max(bx), (ay + by) * 0.5, d_avg));
            }
        }
    }
    let c3 = wheels.is_some();
    let wheel_pair_ids = match wheels {
        Some((ia, ib, _, _, _, _)) => (ia, ib),
        None => (usize::MAX, usize::MAX),
    };

    let long_segs: usize = shapes.iter().map(|s| s.long_segs).sum();
    let c4 = long_segs >= 3;

    // 鸟身：上半部大闭合填充块（排除全幅/半幅背景与已选中的轮子）
    let mut body: Option<(f64, f64)> = None; // cx, cy
    let mut best_area = 0.0f64;
    for (si, s) in shapes.iter().enumerate() {
        if si == wheel_pair_ids.0 || si == wheel_pair_ids.1 {
            continue;
        }
        if !s.closed || !s.fill_present {
            continue;
        }
        let bw = s.bbox.2 - s.bbox.0;
        let bh = s.bbox.3 - s.bbox.1;
        if bw <= 0.0 || bh <= 0.0 {
            continue;
        }
        let area = bw * bh;
        // 排除矩形背景块（天空/地面/底色）
        if s.kind == "rect"
            && (area >= 0.30 * wf * hf || (bw >= 0.75 * wf && bh >= 0.30 * hf))
        {
            continue;
        }
        let cx = (s.bbox.0 + s.bbox.2) * 0.5;
        let cy = (s.bbox.1 + s.bbox.3) * 0.5;
        if cy > 0.70 * hf {
            continue;
        }
        if bw < 0.08 * wf || bh < 0.05 * hf {
            continue;
        }
        if area < 0.015 * wf * hf {
            continue;
        }
        if area > best_area {
            best_area = area;
            body = Some((cx, cy));
        }
    }
    let c5 = body.is_some();

    // 暖色（喙/腿）
    let mut warm = 0usize;
    let (mut wx0, mut wx1) = (usize::MAX, 0usize);
    for y in 0..h {
        for x in 0..w {
            let o = (y * w + x) * 3;
            let (r, g, b) = (
                rgb[o] as f32 / 255.0,
                rgb[o + 1] as f32 / 255.0,
                rgb[o + 2] as f32 / 255.0,
            );
            if r > 0.72 && g > 0.22 && g < 0.92 && b < 0.52 && (r - b) > 0.32 {
                warm += 1;
                wx0 = wx0.min(x);
                wx1 = wx1.max(x);
            }
        }
    }
    let warm_ratio = warm as f64 / (wf * hf);
    let warm_w = if warm > 0 {
        (wx1 - wx0 + 1) as f64 / wf
    } else {
        0.0
    };
    let c6 = warm_ratio >= 0.0004 && warm_ratio <= 0.55 && warm_w >= 0.03;

    // 头部：身体上方的小闭合填充块
    let mut head = false;
    if let Some((_, bcy)) = body {
        for s in shapes {
            if !s.closed || !s.fill_present {
                continue;
            }
            let bw = s.bbox.2 - s.bbox.0;
            let bh = s.bbox.3 - s.bbox.1;
            if bw <= 0.0 || bh <= 0.0 {
                continue;
            }
            let cy = (s.bbox.1 + s.bbox.3) * 0.5;
            if cy >= bcy {
                continue;
            }
            if bw < 0.02 * wf || bh < 0.02 * hf {
                continue;
            }
            if bw > 0.35 * wf || bh > 0.35 * hf {
                continue;
            }
            if bw * bh < 0.0008 * wf * hf {
                continue;
            }
            head = true;
            break;
        }
    }
    let eye = has_eye_blob(rgb, w, h, body.map(|b| b.1));
    let c7 = head || eye;

    let c8 = match (wheels, body) {
        (Some((_, _, mincx, maxcx, wcy, d_avg)), Some((bcx, bcy))) => {
            wcy > bcy + 0.02 * hf
                && bcx >= mincx - 0.5 * d_avg
                && bcx <= maxcx + 0.5 * d_avg
        }
        _ => false,
    };

    let checks = [c1, c2, c3, c4, c5, c6, c7, c8];
    let score = checks.iter().filter(|x| **x).count();
    let tier = if !c1 || !c2 {
        "FAIL"
    } else if score == 8 {
        "PASS"
    } else if score >= 6 {
        "WARN"
    } else {
        "FAIL"
    };
    let failed: Vec<&'static str> = names
        .iter()
        .zip(checks.iter())
        .filter(|(_, ok)| !**ok)
        .map(|(n, _)| *n)
        .collect();
    let details = format!(
        "wheels_pair={} long_segs={} body={} warm_ratio={:.4} warm_w={:.3} head={} eye={} unsafe={}",
        c3, long_segs, c5, warm_ratio, warm_w, head, eye, stats.unsafe_count
    );
    JudgeResult {
        score,
        total: 8,
        checks,
        details,
        tier,
        failed,
    }
}

fn has_eye_blob(rgb: &[u8], w: usize, h: usize, body_cy: Option<f64>) -> bool {
    let n = w * h;
    let mut seen = vec![false; n];
    let mut stack: Vec<usize> = Vec::new();
    let max_area = (0.01 * w as f64 * h as f64).max(8.0) as usize;
    let max_side = (0.06 * w as f64).max(6.0) as usize;
    for start in 0..n {
        if seen[start] {
            continue;
        }
        let o = start * 3;
        let lum = 0.299 * rgb[o] as f32 + 0.587 * rgb[o + 1] as f32 + 0.114 * rgb[o + 2] as f32;
        if lum >= 56.0 {
            seen[start] = true;
            continue;
        }
        let mut area = 0usize;
        let (mut sx0, mut sy0, mut sx1, mut sy1) = (usize::MAX, usize::MAX, 0usize, 0usize);
        let mut sumy = 0.0f64;
        let mut overflow = false;
        stack.clear();
        stack.push(start);
        seen[start] = true;
        while let Some(idx) = stack.pop() {
            let y = idx / w;
            let x = idx % w;
            area += 1;
            if area > max_area {
                overflow = true;
            }
            if !overflow {
                sx0 = sx0.min(x);
                sx1 = sx1.max(x);
                sy0 = sy0.min(y);
                sy1 = sy1.max(y);
                sumy += y as f64;
            }
            for &(dx, dy) in &[(1isize, 0isize), (-1, 0), (0, 1), (0, -1)] {
                let nx = x as isize + dx;
                let ny = y as isize + dy;
                if nx < 0 || ny < 0 || nx >= w as isize || ny >= h as isize {
                    continue;
                }
                let ni = ny as usize * w + nx as usize;
                if seen[ni] {
                    continue;
                }
                let oo = ni * 3;
                let l2 =
                    0.299 * rgb[oo] as f32 + 0.587 * rgb[oo + 1] as f32 + 0.114 * rgb[oo + 2] as f32;
                if l2 < 56.0 {
                    seen[ni] = true;
                    stack.push(ni);
                }
            }
        }
        if !overflow
            && area >= 2
            && area <= max_area
            && (sx1 - sx0 + 1) <= max_side
            && (sy1 - sy0 + 1) <= max_side
        {
            let cy = sumy / area as f64;
            let ok_y = match body_cy {
                Some(b) => cy < b,
                None => cy < 0.6 * h as f64,
            };
            if ok_y {
                return true;
            }
        }
    }
    false
}

// ───────────────────────── 单文件探针 ─────────────────────────

const SS: usize = 2; // 超采样倍率（最终输出像素 = 内部像素 / SS）

struct JudgeLine {
    text: String,
    tier: &'static str,
}

struct ProbeOutcome {
    line: String,
    judge: Option<JudgeLine>,
}

fn probe_one(path: &Path, out_dir: &Path, judge_mode: bool) -> Result<ProbeOutcome, String> {
    let src = fs::read_to_string(path).map_err(|e| format!("读取失败：{}", e))?;
    let root = parse_xml(&src)?;

    let mut css: CssMap = HashMap::new();
    let mut grads: HashMap<String, GradientDef> = HashMap::new();
    let mut clips: HashMap<String, Node> = HashMap::new();
    collect_defs(&root, &mut css, &mut grads, &mut clips);

    // 尺寸：viewBox 优先；否则 width/height
    let mut vb = (0.0f64, 0.0f64, 0.0f64, 0.0f64);
    if let Some(v) = root.attr("viewBox").or_else(|| root.attr("viewbox")) {
        let nums = parse_nums(v);
        if nums.len() >= 4 && nums[2] > 0.0 && nums[3] > 0.0 {
            vb = (nums[0], nums[1], nums[2], nums[3]);
        }
    }
    let w_attr = root.attr("width").and_then(first_num);
    let h_attr = root.attr("height").and_then(first_num);
    if vb.2 <= 0.0 || vb.3 <= 0.0 {
        match (w_attr, h_attr) {
            (Some(w), Some(h)) if w > 0.0 && h > 0.0 => vb = (0.0, 0.0, w, h),
            _ => return Err("缺 viewBox 且 width/height 不可用".to_string()),
        }
    }

    // 输出尺寸：源 2x，最长边 ≤ 1000
    let mut s_out = 2.0f64;
    let long = vb.2.max(vb.3);
    if long * s_out > 1000.0 {
        s_out = 1000.0 / long;
    }
    let out_w = ((vb.2 * s_out).round() as usize).max(1);
    let out_h = ((vb.3 * s_out).round() as usize).max(1);
    let iw = out_w * SS;
    let ih = out_h * SS;
    let sx = iw as f64 / vb.2;
    let sy = ih as f64 / vb.3;
    let view = Aff {
        a: sx,
        b: 0.0,
        c: 0.0,
        d: sy,
        e: -vb.0 * sx,
        f: -vb.1 * sy,
    };

    let mut stats = Stats::new();
    let cv;
    {
        let mut ctx = Ctx {
            cv: Canvas::new(iw, ih),
            css: &css,
            grads: &grads,
            clips: &clips,
            stats: &mut stats,
            view,
            view_scale: sx,
            inner_w: iw,
            inner_h: ih,
        };
        draw_node(&root, Aff::ident(), &Style::default(), &mut ctx);
        cv = ctx.cv;
    }

    if stats.shapes == 0 {
        return Err("合法 XML 但 0 个可绘制形状".to_string());
    }

    // 降采样 + 墨迹统计
    let mut rgb = vec![0u8; out_w * out_h * 3];
    let mut ink = 0usize;
    let (mut bx0, mut by0, mut bx1, mut by1) = (usize::MAX, usize::MAX, 0usize, 0usize);
    for y in 0..out_h {
        for x in 0..out_w {
            let mut sr = 0.0f32;
            let mut sg = 0.0f32;
            let mut sb = 0.0f32;
            for dy in 0..SS {
                for dx in 0..SS {
                    let p = cv.px[(y * SS + dy) * iw + (x * SS + dx)];
                    sr += p[0];
                    sg += p[1];
                    sb += p[2];
                }
            }
            let n = (SS * SS) as f32;
            let (r, g, b) = (sr / n, sg / n, sb / n);
            let o = (y * out_w + x) * 3;
            rgb[o] = (r.clamp(0.0, 1.0) * 255.0).round() as u8;
            rgb[o + 1] = (g.clamp(0.0, 1.0) * 255.0).round() as u8;
            rgb[o + 2] = (b.clamp(0.0, 1.0) * 255.0).round() as u8;
            if r < 0.98 || g < 0.98 || b < 0.98 {
                ink += 1;
                bx0 = bx0.min(x);
                by0 = by0.min(y);
                bx1 = bx1.max(x);
                by1 = by1.max(y);
            }
        }
    }
    let ink_ratio = ink as f64 / (out_w * out_h) as f64;
    if ink == 0 {
        return Err("渲染结果全白（ink=0）".to_string());
    }

    fs::create_dir_all(out_dir).map_err(|e| format!("建输出目录失败：{}", e))?;
    let stem = path
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "out".to_string());
    let png_path = out_dir.join(format!("{}.png", stem));
    let png = png_encode(out_w as u32, out_h as u32, &rgb);
    fs::write(&png_path, &png).map_err(|e| format!("PNG 写入失败：{}", e))?;

    // 去重 notes
    let mut unsupported = stats.unsupported.clone();
    unsupported.sort();
    unsupported.dedup();
    let mut unknown = stats.unknown_colors.clone();
    unknown.sort();
    unknown.dedup();

    let line = format!(
        "SVG_PROBE_OK file={} bytes={} view={}x{} out={}x{} elements={} shapes={} paths={} circles={} ellipses={} rects={} lines={} polygons={} grad_approx={} clip_ignored={} ink_ratio={:.4} bbox=[{},{}..{},{}] png={} png_bytes={} unsupported=[{}] unknown_colors=[{}]",
        path.file_name().map(|s| s.to_string_lossy().to_string()).unwrap_or_default(),
        src.len(),
        vb.2,
        vb.3,
        out_w,
        out_h,
        stats.elements,
        stats.shapes,
        stats.paths,
        stats.circles,
        stats.ellipses,
        stats.rects,
        stats.lines,
        stats.polygons,
        stats.grad_approx,
        stats.clip_ignored,
        ink_ratio,
        bx0,
        by0,
        bx1,
        by1,
        png_path.display(),
        png.len(),
        unsupported.join(";"),
        unknown.join(";"),
    );
    let judge = if judge_mode {
        let jr = judge_svg(&stats, &rgb, out_w, out_h, ink_ratio);
        let checks_s: Vec<String> = jr
            .checks
            .iter()
            .map(|b| if *b { "1".to_string() } else { "0".to_string() })
            .collect();
        let text = format!(
            "SVG_JUDGE_{} file={} score={}/{} tier={} checks=[{}] fail=[{}] {}",
            jr.tier,
            path.file_name()
                .map(|s| s.to_string_lossy().to_string())
                .unwrap_or_default(),
            jr.score,
            jr.total,
            jr.tier,
            checks_s.join(","),
            jr.failed.join(","),
            jr.details,
        );
        Some(JudgeLine {
            text,
            tier: jr.tier,
        })
    } else {
        None
    };
    Ok(ProbeOutcome { line, judge })
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let mut out_dir: Option<PathBuf> = None;
    let mut inputs: Vec<PathBuf> = Vec::new();
    let mut judge_mode = false;
    let mut i = 0;
    while i < args.len() {
        if args[i] == "--out" {
            i += 1;
            if i < args.len() {
                out_dir = Some(PathBuf::from(&args[i]));
            }
        } else if args[i] == "--judge" {
            judge_mode = true;
        } else if args[i] == "--help" || args[i] == "-h" {
            println!("用法: svg-probe [--judge] [--out 输出目录] <a.svg | 目录> [更多...]");
            std::process::exit(0);
        } else {
            inputs.push(PathBuf::from(&args[i]));
        }
        i += 1;
    }
    if inputs.is_empty() {
        eprintln!("用法: svg-probe [--judge] [--out 输出目录] <a.svg | 目录> [更多...]");
        std::process::exit(2);
    }
    let mut files: Vec<PathBuf> = Vec::new();
    for p in &inputs {
        if p.is_dir() {
            if let Ok(rd) = fs::read_dir(p) {
                let mut v: Vec<PathBuf> = rd
                    .filter_map(|e| e.ok().map(|e| e.path()))
                    .filter(|q| {
                        q.extension()
                            .map(|e| e.eq_ignore_ascii_case("svg"))
                            .unwrap_or(false)
                    })
                    .collect();
                v.sort();
                files.extend(v);
            }
        } else {
            files.push(p.clone());
        }
    }
    if files.is_empty() {
        println!("SVG_PROBE_SUMMARY files=0 ok=0 fail=0");
        std::process::exit(1);
    }
    let out = out_dir.unwrap_or_else(|| PathBuf::from("bench/svg_out"));
    let mut ok = 0usize;
    let mut fail = 0usize;
    let mut j_pass = 0usize;
    let mut j_warn = 0usize;
    let mut j_fail = 0usize;
    for f in &files {
        match probe_one(f, &out, judge_mode) {
            Ok(o) => {
                println!("{}", o.line);
                ok += 1;
                if let Some(jl) = o.judge {
                    println!("{}", jl.text);
                    match jl.tier {
                        "PASS" => j_pass += 1,
                        "WARN" => j_warn += 1,
                        _ => j_fail += 1,
                    }
                }
            }
            Err(e) => {
                println!(
                    "SVG_PROBE_FAIL file={} reason={}",
                    f.file_name()
                        .map(|s| s.to_string_lossy().to_string())
                        .unwrap_or_default(),
                    e
                );
                fail += 1;
                if judge_mode {
                    j_fail += 1;
                }
            }
        }
    }
    println!(
        "SVG_PROBE_SUMMARY files={} ok={} fail={}",
        files.len(),
        ok,
        fail
    );
    if judge_mode {
        println!(
            "SVG_JUDGE_SUMMARY files={} pass={} warn={} fail={}",
            files.len(),
            j_pass,
            j_warn,
            j_fail
        );
    }
    if fail > 0 || (judge_mode && j_fail > 0) {
        std::process::exit(1);
    }
}
