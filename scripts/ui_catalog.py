#!/usr/bin/env python3
import json, os, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_CODE = ROOT / "lang/libs/ui_kit/src/generated_catalog.ch"
CATALOG = ROOT / "lang/docs/ui/catalog.json"
LLMS = ROOT / "lang/docs/ui/llms.txt"
SKILL = ROOT / ".agents/skills/ui/SKILL.md"
PAGE = ROOT / "lang/docs/ui/catalog.md"

COMPONENTS = [
    {
        "name": "Badge",
        "module": "ui_kit",
        "summary": "Compact status/category label.",
        "props": [
            ("label", "string_view", True, "", []),
            ("tone", "BadgeTone", False, "Neutral", ["Neutral", "Primary", "Success", "Danger", "Warning"]),
            ("size", "BadgeSize", False, "Md", ["Sm", "Md"]),
            ("test_id", "string_view", False, "", []),
        ],
        "slots": [],
        "children": False,
        "variants": ["tone", "size"],
        "defaults": ["tone=Neutral", "size=Md"],
        "required_a11y": ["name"],
        "keyboard": [],
        "states": ["default", "dark", "high-contrast", "compact", "text200"],
        "examples": [
            ("Primary", "let n = badge(b, key(\"badge\"), BadgeProps.make(\"New\", BadgeTone.Primary))"),
            ("Danger", "let n = badge(b, key(\"badge\"), BadgeProps.make(\"Error\", BadgeTone.Danger, BadgeSize.Sm))"),
        ],
        "a11y": {"role": "Status", "states": [], "relations": []},
        "tags": ["status", "label"],
    },
    {
        "name": "Divider",
        "module": "ui_kit",
        "summary": "Horizontal or vertical separator.",
        "props": [
            ("axis", "DividerAxis", False, "Horizontal", ["Horizontal", "Vertical"]),
            ("inset", "bool", False, "false", []),
            ("test_id", "string_view", False, "", []),
        ],
        "slots": [],
        "children": False,
        "variants": ["axis"],
        "defaults": ["axis=Horizontal", "inset=false"],
        "required_a11y": [],
        "keyboard": [],
        "states": ["default", "dark", "high-contrast", "compact", "text200"],
        "examples": [
            ("Horizontal", "let n = divider(b, key(\"div\"), DividerProps.make())"),
            ("Vertical", "let n = divider(b, key(\"div\"), DividerProps.make(DividerAxis.Vertical))"),
        ],
        "a11y": {"role": "Separator", "states": [], "relations": []},
        "tags": ["layout", "separator"],
    },
    {
        "name": "Card",
        "module": "ui_kit",
        "summary": "Token-styled raised surface with free-form children.",
        "props": [
            ("label", "string_view", False, "", []),
            ("padding", "Space", False, "LG", ["None", "XXS", "XS", "SM", "MD", "LG", "XL", "XXL", "XXXL"]),
            ("elevation", "Elevation", False, "Low", ["None", "Low", "Medium", "High"]),
            ("test_id", "string_view", False, "", []),
        ],
        "slots": [],
        "children": True,
        "variants": ["padding", "elevation"],
        "defaults": ["padding=LG", "elevation=Low"],
        "required_a11y": ["name"],
        "keyboard": [],
        "states": ["default", "dark", "high-contrast", "compact", "text200"],
        "examples": [
            ("Basic", "let c = card(b, key(\"card\"), CardProps.make(\"Account\")); b.child(c, b.text(key(\"t\"), \"Ada\", Style.new().text(TextRole.Body)))"),
            ("Compact", "let c = card(b, key(\"card\"), CardProps.make(\"\", Space.MD, Elevation.Medium))"),
        ],
        "a11y": {"role": "Group", "states": [], "relations": []},
        "tags": ["surface", "container"],
    },
]


COMPONENTS += [
    {"name":"Text","module":"ui_kit","summary":"Token-styled text run.","props":[("text","string_view",True,"",[]),("role","TextRole",False,"Body",["Display","H1","H2","H3","H4","Body","BodyStrong","Label","Caption","Code"]),("tone","ColorToken",False,"OnSurface",[]),("align","TextAlign",False,"Start",["Start","Center","End"]),("wrap","WrapMode",False,"NoWrap",["NoWrap","Wrap"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["role","tone","align","wrap"],"defaults":["role=Body","tone=OnSurface","align=Start","wrap=NoWrap"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Body","let n = kit_text(b, key(\"t\"), TextProps.make(\"Hello\"))"),("Wrap","let n = kit_text(b, key(\"t\"), TextProps.make(\"Long text\", TextRole.Body, ColorToken.OnSurface, TextAlign.Start, WrapMode.Wrap))")],"a11y":{"role":"Text","states":[],"relations":[]},"tags":["text"]},
    {"name":"Heading","module":"ui_kit","summary":"Semantic heading levels H1-H4.","props":[("text","string_view",True,"",[]),("level","u8",False,"2",["1","2","3","4"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["level"],"defaults":["level=2"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("H2","let n = heading(b, key(\"h\"), HeadingProps.make(\"Title\"))"),("H4","let n = heading(b, key(\"h\"), HeadingProps.make(\"Small\", 4u8))")],"a11y":{"role":"Heading","states":[],"relations":[]},"tags":["text","heading"]},
    {"name":"Label","module":"ui_kit","summary":"Form/field label text.","props":[("text","string_view",True,"",[]),("tone","ColorToken",False,"OnSurfaceMuted",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone"],"defaults":["tone=OnSurfaceMuted"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Label","let n = label(b, key(\"l\"), LabelProps.make(\"Email\"))"),("Muted","let n = label(b, key(\"l\"), LabelProps.make(\"Hint\", ColorToken.OnSurfaceFaint))")],"a11y":{"role":"Label","states":[],"relations":[]},"tags":["text","form"]},
    {"name":"Icon","module":"ui_kit","summary":"Token-tinted icon with accessible label.","props":[("icon","IconId",True,"",[]),("label","string_view",True,"",[]),("size","Space",False,"MD",["XS","SM","MD","LG"]),("tone","ColorToken",False,"OnSurface",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["size","tone"],"defaults":["size=MD","tone=OnSurface"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Search","let n = icon(b, key(\"i\"), IconProps.make(ui_icons::find(\"search\")!, \"Search\"))"),("Large","let n = icon(b, key(\"i\"), IconProps.make(ui_icons::find(\"settings\")!, \"Settings\", Space.LG))")],"a11y":{"role":"Image","states":[],"relations":[]},"tags":["icon","media"]},
    {"name":"Image","module":"ui_kit","summary":"Token-framed image with alt text and fit.","props":[("src","ImageSource",True,"",[]),("alt","string_view",True,"",[]),("fit","ImageFit",False,"Cover",["Contain","Cover","Fill","None","ScaleDown"]),("width","float",False,"96",[]),("height","float",False,"64",[]),("radius","Radius",False,"MD",["None","XS","SM","MD","LG","XL","Full"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["fit","radius"],"defaults":["fit=Cover","width=96","height=64","radius=MD"],"required_a11y":["alt"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200","missing"],"examples":[("Cover","let n = kit_image(b, key(\"img\"), ImageProps.make(ImageSource.Path(\"asset.png\"), \"Preview\"))"),("Rounded","let n = kit_image(b, key(\"img\"), ImageProps.make(ImageSource.Path(\"asset.png\"), \"Preview\", ImageFit.Contain, 64.0f, 64.0f, Radius.Full))")],"a11y":{"role":"Image","states":[],"relations":[]},"tags":["image","media"]},
    {"name":"Avatar","module":"ui_kit","summary":"Circular image with accessible name.","props":[("src","ImageSource",True,"",[]),("label","string_view",True,"",[]),("size","float",False,"32",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["size"],"defaults":["size=32"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200","missing"],"examples":[("Mina","let n = avatar(b, key(\"av\"), AvatarProps.make(ImageSource.Path(\"avatar.png\"), \"Mina Lee\"))"),("Large","let n = avatar(b, key(\"av\"), AvatarProps.make(ImageSource.Path(\"avatar.png\"), \"Ada Chen\", 48.0f))")],"a11y":{"role":"Image","states":[],"relations":[]},"tags":["image","avatar"]},
    {"name":"Spacer","module":"ui_kit","summary":"Token-sized axis spacer.","props":[("axis","Axis",False,"Vertical",["Horizontal","Vertical"]),("size","Space",False,"MD",["XS","SM","MD","LG","XL"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["axis","size"],"defaults":["axis=Vertical","size=MD"],"required_a11y":[],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Vertical","let n = spacer(b, key(\"s\"), SpacerProps.make())"),("Horizontal","let n = spacer(b, key(\"s\"), SpacerProps.make(Axis.Horizontal, Space.LG))")],"a11y":{"role":"Unknown","states":[],"relations":[]},"tags":["layout","spacing"]},
    {"name":"Surface","module":"ui_kit","summary":"Tone-only surface container with free children.","props":[("tone","SurfaceTone",False,"Raised",["Surface","Raised","Sunken"]),("padding","Space",False,"LG",["None","XXS","XS","SM","MD","LG","XL","XXL","XXXL"]),("radius","Radius",False,"LG",["None","XS","SM","MD","LG","XL","Full"]),("test_id","string_view",False,"",[])],"slots":[],"children":True,"variants":["tone","padding","radius"],"defaults":["tone=Raised","padding=LG","radius=LG"],"required_a11y":[],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Raised","let n = surface(b, key(\"s\"), SurfaceProps.make())"),("Sunken","let n = surface(b, key(\"s\"), SurfaceProps.make(SurfaceTone.Sunken, Space.MD, Radius.MD))")],"a11y":{"role":"Group","states":[],"relations":[]},"tags":["surface","container"]},
    {"name":"Skeleton","module":"ui_kit","summary":"Static loading placeholder with no animation.","props":[("width","float",False,"120",[]),("height","float",False,"12",[]),("radius","Radius",False,"SM",["None","XS","SM","MD","LG","XL","Full"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["width","height","radius"],"defaults":["width=120","height=12","radius=SM"],"required_a11y":[],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Line","let n = skeleton(b, key(\"sk\"), SkeletonProps.make())"),("Block","let n = skeleton(b, key(\"sk\"), SkeletonProps.make(160.0f, 48.0f, Radius.MD))")],"a11y":{"role":"ProgressBar","states":["busy"],"relations":[]},"tags":["loading","surface"]},
    {"name":"Link","module":"ui_kit","summary":"Link-styled text with destination metadata.","props":[("text","string_view",True,"",[]),("href","string_view",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":[],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Link","let n = link(b, key(\"ln\"), LinkProps.make(\"Documentation\", \"https://example.com\"))"),("Short","let n = link(b, key(\"ln\"), LinkProps.make(\"Docs\", \"#docs\"))")],"a11y":{"role":"Link","states":[],"relations":[]},"tags":["text","link"]},
    {"name":"Code","module":"ui_kit","summary":"Inline code text on a sunken surface.","props":[("text","string_view",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":[],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Code","let n = code(b, key(\"c\"), CodeProps.make(\"--focus-width: 2px;\"))"),("Short","let n = code(b, key(\"c\"), CodeProps.make(\"fn()\"))")],"a11y":{"role":"Text","states":[],"relations":[]},"tags":["text","code"]},
]

def q(v):
    return json.dumps(v)

def vec_str(items):
    if not items:
        return "vector<string_view>()"
    return "vector<string_view>(&[" + ",".join(q(x) for x in items) + "])"

def gen_code():
    out = ["// Generated by scripts/ui_catalog.py. Do not edit by hand.",
           "using std::string_view;", "using std::vector;", "",
           "public func components() : vector<ComponentMeta> {",
           "    var out=vector<ComponentMeta>()"]
    for ci,c in enumerate(COMPONENTS):
        p=f"c{ci}_"
        out.append(f"    var {p}props=vector<PropMeta>()")
        for pi, (name, typ, req, default, vals) in enumerate(c["props"]):
            out.append(f"    var {p}pv{pi}=vector<string_view>()")
            for val in vals:
                out.append(f"    {p}pv{pi}.push({q(val)})")
            out.append(f"    {p}props.push(PropMeta{{name:{q(name)},type_name:{q(typ)},required:{str(req).lower()},default_value:{q(default)},values:{p}pv{pi}}})")
        out.append(f"    var {p}slots=vector<SlotMeta>()")
        for sl in c["slots"]:
            out.append(f"    {p}slots.push(SlotMeta{{name:{q(sl['name'])},required:{str(sl['required']).lower()},description:{q(sl['description'])}}})")
        for key, vals in [("variants",c["variants"]),("defaults",c["defaults"]),("required",c["required_a11y"]),("keyboard",c["keyboard"]),("states",c["states"]),("astates",c["a11y"]["states"]),("arel",c["a11y"]["relations"]),("tags",c["tags"])]:
            out.append(f"    var {p}{key}=vector<string_view>()")
            for v in vals:
                out.append(f"    {p}{key}.push({q(v)})")
        out.append(f"    var {p}examples=vector<ExampleMeta>()")
        for title, code in c["examples"]:
            out.append(f"    {p}examples.push(ExampleMeta{{title:{q(title)},code:{q(code)}}})")
        a=c["a11y"]
        out.append("    out.push(ComponentMeta{")
        out.append(f"        name:{q(c['name'])},module:{q(c['module'])},summary:{q(c['summary'])},props:{p}props,slots:{p}slots,children:{str(c['children']).lower()},")
        out.append(f"        variants:{p}variants,defaults:{p}defaults,required_a11y:{p}required,keyboard:{p}keyboard,states:{p}states,examples:{p}examples,")
        out.append(f"        a11y:A11yContract{{role:Role.{a['role']},states:{p}astates,relations:{p}arel}},tags:{p}tags}})")
    out += ["    return out", "}", ""]
    return "\n".join(out)

def json_catalog():
    items = []
    for c in COMPONENTS:
        items.append({
            "name": c["name"], "module": c["module"], "summary": c["summary"],
            "props_schema": {
                "$schema": "https://json-schema.org/draft/2020-12/schema",
                "type": "object",
                "properties": {n: ({"type": "string", "enum": vals} if vals else {"type": "string" if t in ("string_view",) else t}) for n,t,req,d,vals in c["props"]},
                "required": [n for n,t,req,d,vals in c["props"] if req],
                "additionalProperties": False,
            },
            "slots": c["slots"], "children": c["children"],
            "variants": c["variants"], "defaults": c["defaults"],
            "required_a11y": c["required_a11y"], "keyboard": c["keyboard"],
            "states": c["states"],
            "examples": [{"title": t, "code": code} for t, code in c["examples"]],
            "a11y_contract": c["a11y"], "tags": c["tags"],
        })
    return json.dumps(items, indent=2) + "\n"

def llms():
    lines = ["# Chemical UI catalog (P4.1)", ""]
    for c in COMPONENTS:
        lines.append(f"## {c['name']}")
        lines.append(c["summary"])
        lines.append("Props: " + ", ".join(f"{n}:{t}" for n,t,req,d,vals in c["props"]))
        lines.append("States: " + ", ".join(c["states"]))
        lines.append("")
    return "\n".join(lines)

def skill():
    lines = ["# Chemical UI components (P4.1)", "",
             "Use components from `ui_kit`; they are pure `ViewBuilder` functions with",
             "metadata in `components()`. All visual values are tokens.", ""]
    for c in COMPONENTS:
        lines += [f"## {c['name']}", c["summary"],
                  "Props: " + ", ".join(n for n,t,req,d,vals in c["props"]),
                  "Examples:"] + [f"- {t}: `{code}`" for t,code in c["examples"]] + [""]
    return "\n".join(lines)

def page():
    lines = ["# Component catalog (P4.1)", ""]
    for c in COMPONENTS:
        lines += [f"## {c['name']}", "", c["summary"], "",
                  "| prop | type | required | default |", "|---|---|---|---|"]
        for n,t,req,d,vals in c["props"]:
            lines.append(f"| `{n}` | `{t}` | {str(req).lower()} | `{d}` |")
        lines += ["", "States: " + ", ".join(c["states"]), "",
                  "Examples:", ""]
        for t,code in c["examples"]:
            lines += [f"**{t}**", "", "```chemical", code, "```", ""]
    return "\n".join(lines)

def outputs():
    return {OUT_CODE: gen_code(), CATALOG: json_catalog(), LLMS: llms(), SKILL: skill(), PAGE: page()}

def main():
    check = "--check" in sys.argv[1:]
    bad = []
    for path, text in outputs().items():
        if check:
            if not path.exists() or path.read_text(encoding="utf-8") != text:
                bad.append(str(path))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
    if check and bad:
        print("ui-catalog: stale: " + ", ".join(bad))
        return 1
    print("ui-catalog: " + ("OK" if check else "wrote catalog/docs"))
    return 0

if __name__ == "__main__":
    sys.exit(main())
