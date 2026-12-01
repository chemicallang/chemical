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


COMPONENTS += [
    {"name":"Button","module":"ui_kit","summary":"Command-backed action button with variants and states.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("variant","ButtonVariant",False,"Secondary",["Primary","Secondary","Ghost","Danger"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("icon","u32",False,"0",[]),("loading","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["variant","size"],"defaults":["variant=Secondary","size=Md","loading=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter activates","Tab focuses"],"states":["default","hover","focus","pressed","disabled","loading","dark","compact","text200"],"examples":[("Primary","let n = button(b, key(\"save\"), ButtonProps.make(\"Save\", CommandId.make(1u32), ButtonVariant.Primary))"),("Danger","let n = button(b, key(\"delete\"), ButtonProps.make(\"Delete\", CommandId.make(2u32), ButtonVariant.Danger, ControlSize.Sm))")],"a11y":{"role":"Button","states":["disabled","busy"],"relations":[]},"tags":["action","control"]},
    {"name":"IconButton","module":"ui_kit","summary":"Command-backed icon-only action.","props":[("icon","IconId",True,"",[]),("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("variant","ButtonVariant",False,"Secondary",["Primary","Secondary","Ghost","Danger"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["variant","size"],"defaults":["variant=Secondary","size=Md","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter activates","Tab focuses"],"states":["default","hover","focus","pressed","disabled","dark","compact","text200"],"examples":[("Settings","let n = icon_button(b, key(\"settings\"), IconButtonProps.make(IconId.make(1u32), \"Settings\", CommandId.make(3u32)))"),("Danger","let n = icon_button(b, key(\"trash\"), IconButtonProps.make(IconId.make(2u32), \"Delete\", CommandId.make(4u32), ButtonVariant.Danger))")],"a11y":{"role":"Button","states":["disabled"],"relations":[]},"tags":["action","icon"]},
    {"name":"Toggle","module":"ui_kit","summary":"Command-backed toggle row.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("checked","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":["checked=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","pressed","disabled","checked","dark","compact","text200"],"examples":[("Toggle","let n = toggle(b, key(\"t\"), ToggleProps.make(\"Enabled\", CommandId.make(5u32), true))"),("Disabled","let n = toggle(b, key(\"t\"), ToggleProps.make(\"Locked\", CommandId.make(6u32), false, true))")],"a11y":{"role":"Switch","states":["checked","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Checkbox","module":"ui_kit","summary":"Command-backed checkbox.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("checked","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":["checked=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","pressed","disabled","checked","dark","compact","text200"],"examples":[("Checkbox","let n = checkbox(b, key(\"c\"), CheckboxProps.make(\"Remember\", CommandId.make(7u32), true))"),("Disabled","let n = checkbox(b, key(\"c\"), CheckboxProps.make(\"Locked\", CommandId.make(8u32), false, true))")],"a11y":{"role":"Checkbox","states":["checked","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Radio","module":"ui_kit","summary":"Single radio option; RadioGroup coordinates selection.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("selected","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":["selected=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter selects","Tab focuses"],"states":["default","hover","focus","pressed","disabled","selected","dark","compact","text200"],"examples":[("Radio","let n = radio(b, key(\"r\"), RadioProps.make(\"Option A\", CommandId.make(9u32), true))"),("Disabled","let n = radio(b, key(\"r\"), RadioProps.make(\"Locked\", CommandId.make(10u32), false, true))")],"a11y":{"role":"Radio","states":["selected","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"RadioGroup","module":"ui_kit","summary":"Exclusive radio group with one command per option.","props":[("label","string_view",True,"",[]),("options","&[string_view]",True,"",[]),("selected","u32",False,"0",[]),("command_base","CommandId",True,"",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["selected"],"defaults":["selected=0","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter selects","Arrow keys move"],"states":["default","hover","focus","disabled","selected","dark","compact","text200"],"examples":[("Group","let n = radio_group(b, key(\"rg\"), RadioGroupProps.make(\"Choice\", options, 0u32, CommandId.make(20u32)))"),("Disabled","let n = radio_group(b, key(\"rg\"), RadioGroupProps.make(\"Choice\", options, 1u32, CommandId.make(30u32), true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Switch","module":"ui_kit","summary":"Command-backed switch row.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("checked","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":["checked=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","pressed","disabled","checked","dark","compact","text200"],"examples":[("On","let n = switch_control(b, key(\"s\"), SwitchProps.make(\"Notifications\", CommandId.make(40u32), true))"),("Off","let n = switch_control(b, key(\"s\"), SwitchProps.make(\"Notifications\", CommandId.make(41u32), false))")],"a11y":{"role":"Switch","states":["checked","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Slider","module":"ui_kit","summary":"Command-backed clamped/stepped value slider.","props":[("label","string_view",True,"",[]),("value","float",True,"",[]),("min_value","float",True,"",[]),("max_value","float",True,"",[]),("step","float",True,"",[]),("command","CommandId",True,"",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["value"],"defaults":["disabled=false"],"required_a11y":["name"],"keyboard":["Arrow keys adjust","Home/End bounds"],"states":["default","hover","focus","disabled","dark","compact","text200"],"examples":[("Slider","let n = slider(b, key(\"sl\"), SliderProps.make(\"Volume\", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(50u32)))"),("Disabled","let n = slider(b, key(\"sl\"), SliderProps.make(\"Volume\", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(51u32), true))")],"a11y":{"role":"Slider","states":["disabled"],"relations":[]},"tags":["value","control"]},
    {"name":"SegmentedControl","module":"ui_kit","summary":"Horizontal exclusive segmented options.","props":[("options","&[string_view]",True,"",[]),("selected","u32",False,"0",[]),("command_base","CommandId",True,"",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["selected"],"defaults":["selected=0","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter selects","Arrow keys move"],"states":["default","hover","focus","disabled","selected","dark","compact","text200"],"examples":[("Segments","let n = segmented_control(b, key(\"seg\"), SegmentedControlProps.make(options, 0u32, CommandId.make(60u32)))"),("Disabled","let n = segmented_control(b, key(\"seg\"), SegmentedControlProps.make(options, 1u32, CommandId.make(70u32), true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"ToggleGroup","module":"ui_kit","summary":"Single or multiple toggle group with one command per option.","props":[("options","&[string_view]",True,"",[]),("selected_mask","u32",False,"0",[]),("command_base","CommandId",True,"",[]),("multiple","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["selected_mask"],"defaults":["selected_mask=0","multiple=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","disabled","checked","dark","compact","text200"],"examples":[("Group","let n = toggle_group(b, key(\"tg\"), ToggleGroupProps.make(options, 1u32, CommandId.make(80u32)))"),("Multiple","let n = toggle_group(b, key(\"tg\"), ToggleGroupProps.make(options, 3u32, CommandId.make(90u32), true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["selection","control"]},
]


COMPONENTS += [
    {"name":"TextInput","module":"ui_kit","summary":"Controlled single-line text field over the P2.4 edit core.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("placeholder","string_view",False,"",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("prefix","string_view",False,"",[]),("suffix","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("clearable","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("secure","bool",False,"false",[]),("required","bool",False,"false",[]),("invalid","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["secure","clearable","invalid"],"defaults":["max_length=0","show_count=false","clearable=false","read_only=false","disabled=false","secure=false","required=false","invalid=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","Ctrl+Z/Y undo/redo"],"states":["empty","focus","filled","error","disabled","read-only","secure","clear","count","dark","compact","text200"],"examples":[("Name","let n = text_input(b, key(\"name\"), TextInputProps.make(\"Name\", \"Ada\", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(3u32), \"Type your name\", \"Hint\"))"),("Error","let n = text_input(b, key(\"email\"), TextInputProps.make(\"Email\", \"bad\", CommandId.make(4u32), CommandId.make(5u32), CommandId.make(6u32), \"Email\", \"\", \"Enter a valid email\", \"\", \"\", 64u32, true, false, false, false, false, true, true))")],"a11y":{"role":"TextField","states":["disabled","readonly","required","invalid","secure"],"relations":[]},"tags":["input","form"]},
    {"name":"TextArea","module":"ui_kit","summary":"Multiline controlled text field with newline and wrap support.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("rows","u32",False,"3",[]),("placeholder","string_view",False,"",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("required","bool",False,"false",[]),("invalid","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["rows","invalid"],"defaults":["rows=3","max_length=0","show_count=false","read_only=false","disabled=false","required=false","invalid=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Ctrl+Enter submits","newlines accepted"],"states":["empty","focus","filled","error","disabled","read-only","count","dark","compact","text200"],"examples":[("Notes","let n = text_area(b, key(\"notes\"), TextInputProps.make(\"Notes\", \"Line one\\nLine two\", CommandId.make(10u32), CommandId.make(11u32), CommandId.make(0u32)), 3u32)"),("Error","let n = text_area(b, key(\"notes\"), TextInputProps.make(\"Notes\", \"\", CommandId.make(12u32), CommandId.make(13u32), CommandId.make(0u32), \"\", \"\", \"Required\", \"\", \"\", 0u32, false, false, false, false, false, true, true), 4u32)")],"a11y":{"role":"MultilineTextField","states":["disabled","readonly","required","invalid"],"relations":[]},"tags":["input","form"]},
    {"name":"SearchField","module":"ui_kit","summary":"Search field with prefix and clear command.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("placeholder","string_view",False,"Search",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["clear"],"defaults":["placeholder=Search","clearable=true","max_length=0","show_count=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","clear command"],"states":["empty","focus","filled","clear","disabled","read-only","dark","compact","text200"],"examples":[("Search","let n = search_field(b, key(\"search\"), TextInputProps.make(\"Search\", \"chemical\", CommandId.make(20u32), CommandId.make(21u32), CommandId.make(22u32), \"Search\"))"),("Empty","let n = search_field(b, key(\"search\"), TextInputProps.make(\"Search\", \"\", CommandId.make(23u32), CommandId.make(24u32), CommandId.make(25u32), \"Search docs\"))")],"a11y":{"role":"SearchBox","states":["disabled","readonly"],"relations":[]},"tags":["input","search"]},
    {"name":"PasswordField","module":"ui_kit","summary":"Secure text field; values are always redacted.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("placeholder","string_view",False,"Password",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("required","bool",False,"false",[]),("invalid","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["invalid"],"defaults":["secure=true","placeholder=Password","max_length=0","show_count=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","secure redaction"],"states":["empty","focus","filled","error","disabled","read-only","secure","dark","compact","text200"],"examples":[("Password","let n = password_field(b, key(\"password\"), TextInputProps.make(\"Password\", \"hunter2\", CommandId.make(30u32), CommandId.make(31u32), CommandId.make(0u32), \"Password\"))"),("Required","let n = password_field(b, key(\"password\"), TextInputProps.make(\"Password\", \"\", CommandId.make(32u32), CommandId.make(33u32), CommandId.make(0u32), \"Password\", \"\", \"Required\", \"\", \"\", 0u32, false, false, false, false, false, true, false))")],"a11y":{"role":"TextField","states":["disabled","readonly","required","invalid","secure"],"relations":[]},"tags":["input","form","secure"]},
    {"name":"NumberField","module":"ui_kit","summary":"Numeric text field with min/max/step validation metadata.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("min_value","float",True,"",[]),("max_value","float",True,"",[]),("step","float",True,"",[]),("placeholder","string_view",False,"0",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("read_only","bool",False,"false",[]),("required","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["invalid"],"defaults":["placeholder=0","invalid=false","disabled=false","read_only=false","required=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","Arrow/Home/End after commit"],"states":["empty","focus","filled","error","disabled","read-only","number-invalid","dark","compact","text200"],"examples":[("Count","let n = number_field(b, key(\"count\"), NumberFieldProps.make(TextInputProps.make(\"Count\", \"42\", CommandId.make(40u32), CommandId.make(41u32), CommandId.make(0u32), \"0\"), 0.0f, 100.0f, 1.0f))"),("Invalid","let n = number_field(b, key(\"count\"), NumberFieldProps.make(TextInputProps.make(\"Count\", \"abc\", CommandId.make(42u32), CommandId.make(43u32), CommandId.make(0u32), \"0\"), 0.0f, 100.0f, 1.0f, true))")],"a11y":{"role":"Spinbutton","states":["disabled","readonly","required","invalid"],"relations":[]},"tags":["input","number","form"]},
]


COMPONENTS += [
    {"name":"Menu","module":"ui_kit","summary":"Anchored menu with sections, shortcuts, checked/danger/disabled items and command dispatch.","props":[("anchor","NodeId",True,"",[]),("open","bool",True,"",[]),("items","&[MenuEntry]",True,"",[]),("close_command","CommandId",True,"",[]),("selected","u32",False,"0",[]),("width","float",False,"220",[]),("placement","OverlayPlacement",False,"BottomStart",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["open","selected"],"defaults":["selected=0","width=220","placement=BottomStart"],"required_a11y":["name"],"keyboard":["Arrow keys move","Home/End bounds","Enter selects","Escape closes"],"states":["closed","open","hover","focus","selected","disabled","danger","dark","compact","text200"],"examples":[("Menu","let n = menu(b, key(\"menu\"), MenuProps.make(anchor, true, items, CommandId.make(1u32), 0u32))"),("Closed","let n = menu(b, key(\"menu\"), MenuProps.make(anchor, false, items, CommandId.make(2u32)))")],"a11y":{"role":"Menu","states":["disabled","checked","selected"],"relations":[]},"tags":["overlay","menu","command"]},
    {"name":"Popover","module":"ui_kit","summary":"Anchored popover with placement, flip/clamp, modal focus trap and command close.","props":[("anchor","NodeId",True,"",[]),("open","bool",True,"",[]),("close_command","CommandId",True,"",[]),("placement","OverlayPlacement",False,"BottomStart",[]),("gap","float",False,"6",[]),("width","float",False,"240",[]),("modal","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":True,"variants":["open","modal"],"defaults":["placement=BottomStart","gap=6","width=240","modal=false"],"required_a11y":["name"],"keyboard":["Escape closes","Tab trapped when modal","focus restored on close"],"states":["closed","open","focus","modal","flip","clamp","dark","compact","text200"],"examples":[("Popover","let n = popover(b, key(\"pop\"), PopoverProps.make(anchor, true, CommandId.make(3u32)))"),("Modal","let n = popover(b, key(\"pop\"), PopoverProps.make(anchor, true, CommandId.make(4u32), OverlayPlacement.BottomStart, 6.0f, 260.0f, true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["overlay","popover"]},
    {"name":"Tooltip","module":"ui_kit","summary":"Hover/focus tooltip with deterministic delay, placement and max width.","props":[("anchor","NodeId",True,"",[]),("visible","bool",True,"",[]),("text","string_view",True,"",[]),("placement","OverlayPlacement",False,"TopStart",[]),("gap","float",False,"6",[]),("max_width","float",False,"240",[]),("delay_ms","u32",False,"500",[]),("shown_at_ms","double",False,"0",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["visible","placement"],"defaults":["placement=TopStart","gap=6","max_width=240","delay_ms=500"],"required_a11y":["name"],"keyboard":["hover/focus delayed","no focus trap"],"states":["hidden","visible","hover","focus","dark","compact","text200"],"examples":[("Tooltip","let n = tooltip(b, key(\"tip\"), TooltipProps.make(anchor, true, \"Tooltip content\"))"),("Delayed","let n = tooltip(b, key(\"tip\"), TooltipProps.make(anchor, true, \"Delayed\", OverlayPlacement.TopStart, 6.0f, 220.0f, 500u32, 0.0))")],"a11y":{"role":"Tooltip","states":[],"relations":[]},"tags":["overlay","tooltip"]},
    {"name":"CommandPalette","module":"ui_kit","summary":"Searchable command palette with groups, shortcuts, empty state and command dispatch.","props":[("open","bool",True,"",[]),("query","string_view",True,"",[]),("commands","&[PaletteCommand]",True,"",[]),("anchor","NodeId",True,"",[]),("selected","u32",False,"0",[]),("width","float",False,"380",[]),("placement","OverlayPlacement",False,"Center",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["open","selected"],"defaults":["selected=0","width=380","placement=Center"],"required_a11y":["name"],"keyboard":["type to filter","Arrow keys move","Enter selects","Escape closes","focus trap"],"states":["closed","open","query","empty","focus","selected","disabled","dark","compact","text200"],"examples":[("Palette","let n = command_palette(b, key(\"palette\"), CommandPaletteProps.make(true, \"file\", commands, anchor))"),("Empty","let n = command_palette(b, key(\"palette\"), CommandPaletteProps.make(true, \"zzz\", commands, anchor))")],"a11y":{"role":"Menu","states":["disabled","selected"],"relations":[]},"tags":["overlay","command","palette"]},
]


COMPONENTS += [
    {"name":"Dialog","module":"ui_kit","summary":"Modal dialog with title, description, scrollable body, actions and scrim.","props":[("open","bool",True,"",[]),("title","string_view",True,"",[]),("description","string_view",True,"",[]),("actions","&[DialogAction]",True,"",[]),("close_command","CommandId",True,"",[]),("width","float",False,"420",[]),("body_height","float",False,"220",[]),("danger","bool",False,"false",[]),("modal","bool",False,"true",[]),("scrim","bool",False,"true",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"body","required":False,"description":"scrollable body content"}],"children":False,"variants":["danger","modal","scrim"],"defaults":["width=420","body_height=220","danger=false","modal=true","scrim=true"],"required_a11y":["name"],"keyboard":["Escape closes","focus trap","Tab cycles actions"],"states":["closed","open","focus","danger","modal","scrim","dark","compact","text200"],"examples":[("Dialog","let d = dialog(b, key(\"dialog\"), DialogProps.make(true, \"Edit profile\", \"Update your details\", actions, CommandId.make(1u32)))"),("Danger","let d = confirm_dialog(b, key(\"confirm\"), DialogProps.make(true, \"Delete item\", \"Cannot be undone\", actions, CommandId.make(2u32), 420.0f, 160.0f, true))")],"a11y":{"role":"Dialog","states":["modal","disabled"],"relations":[]},"tags":["overlay","modal","dialog"]},
    {"name":"AlertDialog","module":"ui_kit","summary":"Alert dialog variant with a modal scrim and explicit actions.","props":[("open","bool",True,"",[]),("title","string_view",True,"",[]),("description","string_view",True,"",[]),("actions","&[DialogAction]",True,"",[]),("close_command","CommandId",True,"",[]),("width","float",False,"420",[]),("body_height","float",False,"180",[]),("danger","bool",False,"false",[]),("modal","bool",False,"true",[]),("scrim","bool",False,"true",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"body","required":False,"description":"scrollable body content"}],"children":False,"variants":["danger"],"defaults":["width=420","body_height=180","danger=false","modal=true","scrim=true"],"required_a11y":["name"],"keyboard":["Escape closes","focus trap"],"states":["closed","open","focus","danger","modal","dark","compact","text200"],"examples":[("Alert","let d = alert_dialog(b, key(\"alert\"), DialogProps.make(true, \"Heads up\", \"Something happened\", actions, CommandId.make(3u32)))")],"a11y":{"role":"AlertDialog","states":["modal"],"relations":[]},"tags":["overlay","modal","alert"]},
    {"name":"ConfirmDialog","module":"ui_kit","summary":"Confirmation dialog with danger styling and explicit confirm/cancel actions.","props":[("open","bool",True,"",[]),("title","string_view",True,"",[]),("description","string_view",True,"",[]),("actions","&[DialogAction]",True,"",[]),("close_command","CommandId",True,"",[]),("width","float",False,"420",[]),("body_height","float",False,"160",[]),("danger","bool",False,"true",[]),("modal","bool",False,"true",[]),("scrim","bool",False,"true",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"body","required":False,"description":"scrollable body content"}],"children":False,"variants":["danger"],"defaults":["width=420","body_height=160","danger=true","modal=true","scrim=true"],"required_a11y":["name"],"keyboard":["Escape closes","focus trap","Enter confirms"],"states":["closed","open","focus","danger","modal","dark","compact","text200"],"examples":[("Confirm","let d = confirm_dialog(b, key(\"confirm\"), DialogProps.make(true, \"Delete item\", \"Cannot be undone\", actions, CommandId.make(4u32)))")],"a11y":{"role":"AlertDialog","states":["modal"],"relations":[]},"tags":["overlay","modal","confirm"]},
    {"name":"Sheet","module":"ui_kit","summary":"Side or bottom sheet with size, scrim, modal focus trap and actions.","props":[("open","bool",True,"",[]),("side","SheetSide",True,"",[]),("size","float",True,"",[]),("title","string_view",True,"",[]),("description","string_view",True,"",[]),("actions","&[DialogAction]",True,"",[]),("close_command","CommandId",True,"",[]),("body_height","float",False,"240",[]),("modal","bool",False,"true",[]),("scrim","bool",False,"true",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"body","required":False,"description":"scrollable body content"}],"children":False,"variants":["side","modal"],"defaults":["body_height=240","modal=true","scrim=true"],"required_a11y":["name"],"keyboard":["Escape closes","focus trap"],"states":["closed","open","left","right","bottom","modal","dark","compact","text200"],"examples":[("Sheet","let s = sheet(b, key(\"sheet\"), SheetProps.make(true, SheetSide.Right, 240.0f, \"Filters\", \"Choose filters\", actions, CommandId.make(5u32)))"),("Bottom","let s = sheet(b, key(\"sheet\"), SheetProps.make(true, SheetSide.Bottom, 180.0f, \"Details\", \"\", actions, CommandId.make(6u32)))")],"a11y":{"role":"Dialog","states":["modal"],"relations":[]},"tags":["overlay","sheet","modal"]},
    {"name":"Toast","module":"ui_kit","summary":"Single toast row with tone, body, action and close command.","props":[("title","string_view",True,"",[]),("body","string_view",True,"",[]),("tone","ToastTone",True,"",[]),("action_label","string_view",True,"",[]),("action_command","CommandId",True,"",[]),("close_command","CommandId",True,"",[]),("duration_ms","u32",False,"5000",[]),("shown_at_ms","double",False,"0",[]),("paused","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone"],"defaults":["duration_ms=5000","paused=false"],"required_a11y":["name"],"keyboard":["action/close buttons focusable","auto-dismiss data-only"],"states":["info","success","warning","danger","paused","dark","compact","text200"],"examples":[("Toast","let t = toast(b, key(\"toast\"), ToastData.make(\"Saved\", \"All changes saved\", ToastTone.Success, \"Undo\", CommandId.make(7u32), CommandId.make(8u32)))")],"a11y":{"role":"Status","states":["live"],"relations":[]},"tags":["feedback","toast"]},
    {"name":"ToastHost","module":"ui_kit","summary":"Bounded toast stack with deterministic auto-dismiss metadata and live-region rows.","props":[("toasts","&[ToastData]",True,"",[]),("max_visible","u32",False,"3",[]),("placement","OverlayPlacement",False,"TopEnd",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["placement"],"defaults":["max_visible=3","placement=TopEnd"],"required_a11y":["name"],"keyboard":["action/close buttons focusable","no focus trap"],"states":["empty","stack","limit","success","danger","dark","compact","text200"],"examples":[("Stack","let t = toast_host(b, key(\"toasts\"), ToastHostProps.make(toasts, 3u32))")],"a11y":{"role":"Status","states":["live"],"relations":[]},"tags":["feedback","toast","stack"]},
    {"name":"Scrim","module":"ui_kit","summary":"Full-window scrim overlay used by modal surfaces.","props":[("open","bool",True,"",[])],"slots":[],"children":False,"variants":["open"],"defaults":[],"required_a11y":["name"],"keyboard":["no focus trap"],"states":["closed","open","dark","compact","text200"],"examples":[("Scrim","let n = scrim(b, key(\"scrim\"), true)")],"a11y":{"role":"Custom","states":[],"relations":[]},"tags":["overlay","scrim"]},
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
