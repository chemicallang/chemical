#!/usr/bin/env python3
import json, os, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_CODE = ROOT / "lang/libs/ui_kit/src/generated_catalog.ch"
CATALOG = ROOT / "lang/docs/ui/catalog.json"
LLMS = ROOT / "lang/docs/ui/llms.txt"
SKILL = ROOT / ".agents/skills/ui/SKILL.md"
PAGE = ROOT / "lang/docs/ui/catalog.generated.md"

COMPONENTS = [
    {
        "name": "Badge",
        "module": "ui_kit",
        "summary": "Compact status/category label.",
        "props": [
            ("label", "string_view", True, "", []),
            ("tone", "BadgeTone", False, "Neutral", ["Neutral", "Primary", "Success", "Danger", "Warning"]),
            ("size", "BadgeSize", False, "Md", ["Sm", "Md", "Lg"]),
            ("test_id", "string_view", False, "", []),
            ("dot", "bool", False, "false", []),
            ("dot_tone", "ColorToken", False, "Danger", []),
            ("icon", "u32", False, "0", []),
        ],
        "slots": [],
        "children": False,
        "variants": ["tone", "size", "dot", "icon"],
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
            ("inset_px", "float", False, "0", []),
            ("test_id", "string_view", False, "", []),
        ],
        "slots": [],
        "children": False,
        "variants": ["axis", "inset"],
        "defaults": ["axis=Horizontal", "inset=false", "inset_px=0"],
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
            ("width", "Dim", False, "Auto", []),
            ("gap", "Space", False, "SM", ["None", "XXS", "XS", "SM", "MD", "LG", "XL", "XXL", "XXXL"]),
            ("surface", "ColorToken", False, "SurfaceRaised", []),
            ("test_id", "string_view", False, "", []),
        ],
        "slots": [],
        "children": True,
        "variants": ["padding", "elevation", "surface"],
        "defaults": ["padding=LG", "elevation=Low", "surface=SurfaceRaised"],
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
    {"name":"Text","module":"ui_kit","summary":"Token-styled text run.","props":[("text","string_view",True,"",[]),("role","TextRole",False,"Body",["Display","H1","H2","H3","H4","Body","BodyStrong","Label","Caption","Code"]),("tone","ColorToken",False,"OnSurface",[]),("align","TextAlign",False,"Start",["Start","Center","End"]),("wrap","WrapMode",False,"NoWrap",["NoWrap","Wrap"]),("test_id","string_view",False,"",[]),("fill","bool",False,"false",[])],"slots":[],"children":False,"variants":["role","tone","align","wrap","fill"],"defaults":["role=Body","tone=OnSurface","align=Start","wrap=NoWrap","fill=false"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Body","let n = kit_text(b, key(\"t\"), TextProps.make(\"Hello\"))"),("Wrap","let n = kit_text(b, key(\"t\"), TextProps.make(\"Long text\", TextRole.Body, ColorToken.OnSurface, TextAlign.Start, WrapMode.Wrap))")],"a11y":{"role":"Text","states":[],"relations":[]},"tags":["text"]},
    {"name":"Heading","module":"ui_kit","summary":"Semantic heading levels H1-H4.","props":[("text","string_view",True,"",[]),("level","u8",False,"2",["1","2","3","4"]),("test_id","string_view",False,"",[]),("fill","bool",False,"false",[]),("align","TextAlign",False,"Start",["Start","Center","End"])],"slots":[],"children":False,"variants":["level","fill","align"],"defaults":["level=2","fill=false","align=Start"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("H2","let n = heading(b, key(\"h\"), HeadingProps.make(\"Title\"))"),("H4","let n = heading(b, key(\"h\"), HeadingProps.make(\"Small\", 4u8))")],"a11y":{"role":"Heading","states":[],"relations":[]},"tags":["text","heading"]},
    {"name":"Label","module":"ui_kit","summary":"Form/field label text.","props":[("text","string_view",True,"",[]),("tone","ColorToken",False,"OnSurfaceMuted",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone"],"defaults":["tone=OnSurfaceMuted"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Label","let n = label(b, key(\"l\"), LabelProps.make(\"Email\"))"),("Muted","let n = label(b, key(\"l\"), LabelProps.make(\"Hint\", ColorToken.OnSurfaceFaint))")],"a11y":{"role":"Label","states":[],"relations":[]},"tags":["text","form"]},
    {"name":"Icon","module":"ui_kit","summary":"Token-tinted icon with accessible label.","props":[("icon","IconId",True,"",[]),("label","string_view",True,"",[]),("size","Space",False,"MD",["XS","SM","MD","LG"]),("tone","ColorToken",False,"OnSurface",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["size","tone"],"defaults":["size=MD","tone=OnSurface"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Search","let n = icon(b, key(\"i\"), IconProps.make(ui_icons::find(\"search\")!, \"Search\"))"),("Large","let n = icon(b, key(\"i\"), IconProps.make(ui_icons::find(\"settings\")!, \"Settings\", Space.LG))")],"a11y":{"role":"Image","states":[],"relations":[]},"tags":["icon","media"]},
    {"name":"Image","module":"ui_kit","summary":"Token-framed image with alt text and fit.","props":[("src","ImageSource",True,"",[]),("alt","string_view",True,"",[]),("fit","ImageFit",False,"Cover",["Contain","Cover","Fill","None","ScaleDown"]),("width","float",False,"96",[]),("height","float",False,"64",[]),("radius","Radius",False,"MD",["None","XS","SM","MD","LG","XL","Full"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["fit","radius"],"defaults":["fit=Cover","width=96","height=64","radius=MD"],"required_a11y":["alt"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200","missing"],"examples":[("Cover","let n = kit_image(b, key(\"img\"), ImageProps.make(ImageSource.Path(\"asset.png\"), \"Preview\"))"),("Rounded","let n = kit_image(b, key(\"img\"), ImageProps.make(ImageSource.Path(\"asset.png\"), \"Preview\", ImageFit.Contain, 64.0f, 64.0f, Radius.Full))")],"a11y":{"role":"Image","states":[],"relations":[]},"tags":["image","media"]},
    {"name":"Avatar","module":"ui_kit","summary":"Circular image or monogram with accessible name, size-aware typography and tone hooks.","props":[("src","ImageSource",True,"",[]),("label","string_view",True,"",[]),("size","float",False,"32",[]),("test_id","string_view",False,"",[]),("tone","ColorToken",False,"Secondary",[]),("text_tone","ColorToken",False,"OnSecondary",[]),("monogram","string_view",False,"",[])],"slots":[],"children":False,"variants":["size","tone","monogram"],"defaults":["size=32","tone=Secondary","text_tone=OnSecondary","monogram="],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200","missing"],"examples":[("Mina","let n = avatar(b, key(\"av\"), AvatarProps.make(ImageSource.Path(\"avatar.png\"), \"Mina Lee\"))"),("Large","let n = avatar(b, key(\"av\"), AvatarProps.make(ImageSource.Path(\"avatar.png\"), \"Ada Chen\", 48.0f))")],"a11y":{"role":"Image","states":[],"relations":[]},"tags":["image","avatar"]},
    {"name":"Spacer","module":"ui_kit","summary":"Token-sized axis spacer.","props":[("axis","Axis",False,"Vertical",["Horizontal","Vertical"]),("size","Space",False,"MD",["XS","SM","MD","LG","XL"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["axis","size"],"defaults":["axis=Vertical","size=MD"],"required_a11y":[],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Vertical","let n = spacer(b, key(\"s\"), SpacerProps.make())"),("Horizontal","let n = spacer(b, key(\"s\"), SpacerProps.make(Axis.Horizontal, Space.LG))")],"a11y":{"role":"Unknown","states":[],"relations":[]},"tags":["layout","spacing"]},
    {"name":"Surface","module":"ui_kit","summary":"Tone-only surface container with free children.","props":[("tone","SurfaceTone",False,"Raised",["Surface","Raised","Sunken"]),("padding","Space",False,"LG",["None","XXS","XS","SM","MD","LG","XL","XXL","XXXL"]),("radius","Radius",False,"LG",["None","XS","SM","MD","LG","XL","Full"]),("test_id","string_view",False,"",[])],"slots":[],"children":True,"variants":["tone","padding","radius"],"defaults":["tone=Raised","padding=LG","radius=LG"],"required_a11y":[],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Raised","let n = surface(b, key(\"s\"), SurfaceProps.make())"),("Sunken","let n = surface(b, key(\"s\"), SurfaceProps.make(SurfaceTone.Sunken, Space.MD, Radius.MD))")],"a11y":{"role":"Group","states":[],"relations":[]},"tags":["surface","container"]},
    {"name":"Skeleton","module":"ui_kit","summary":"Static or animated loading placeholder; motion respects reduced-motion.","props":[("width","float",False,"120",[]),("height","float",False,"12",[]),("radius","Radius",False,"SM",["None","XS","SM","MD","LG","XL","Full"]),("test_id","string_view",False,"",[]),("animated","bool",False,"false",[])],"slots":[],"children":False,"variants":["width","height","radius","animated"],"defaults":["width=120","height=12","radius=SM","animated=false"],"required_a11y":[],"keyboard":[],"states":["static","animated","reduced-motion","dark","high-contrast","compact","text200"],"examples":[("Animated","let n = skeleton(b, key(\"sk\"), SkeletonProps.make(120.0f, 12.0f, Radius.SM, \"\", true))"),("Static","let n = skeleton(b, key(\"sk\"), SkeletonProps.make(160.0f, 48.0f, Radius.MD, \"\", false))")],"a11y":{"role":"ProgressBar","states":["busy"],"relations":[]},"tags":["loading","surface","feedback"]},
    {"name":"Link","module":"ui_kit","summary":"Link-styled text with destination metadata.","props":[("text","string_view",True,"",[]),("href","string_view",True,"",[]),("test_id","string_view",False,"",[]),("underline","bool",False,"true",[]),("icon","u32",False,"0",[]),("text_role","TextRole",False,"Body",["Display","H1","H2","H3","H4","Body","BodyStrong","Label","Caption","Code"])],"slots":[],"children":False,"variants":["underline","icon","text_role"],"defaults":["underline=true","text_role=Body"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Link","let n = link(b, key(\"ln\"), LinkProps.make(\"Documentation\", \"https://example.com\"))"),("Short","let n = link(b, key(\"ln\"), LinkProps.make(\"Docs\", \"#docs\"))")],"a11y":{"role":"Link","states":[],"relations":[]},"tags":["text","link"]},
    {"name":"Code","module":"ui_kit","summary":"Inline code text on a sunken surface.","props":[("text","string_view",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":[],"required_a11y":["name"],"keyboard":[],"states":["default","dark","high-contrast","compact","text200"],"examples":[("Code","let n = code(b, key(\"c\"), CodeProps.make(\"--focus-width: 2px;\"))"),("Short","let n = code(b, key(\"c\"), CodeProps.make(\"fn()\"))")],"a11y":{"role":"Text","states":[],"relations":[]},"tags":["text","code"]},
]


COMPONENTS += [
    {"name":"Button","module":"ui_kit","summary":"Command-backed action button with variants and states.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("variant","ButtonVariant",False,"Secondary",["Primary","Secondary","Ghost","Danger","GhostDanger","GhostNeutral"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("icon","u32",False,"0",[]),("loading","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["variant","size"],"defaults":["variant=Secondary","size=Md","loading=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter activates","Tab focuses"],"states":["default","hover","focus","pressed","disabled","loading","dark","compact","text200"],"examples":[("Primary","let n = button(b, key(\"save\"), ButtonProps.make(\"Save\", CommandId.make(1u32), ButtonVariant.Primary))"),("Danger","let n = button(b, key(\"delete\"), ButtonProps.make(\"Delete\", CommandId.make(2u32), ButtonVariant.Danger, ControlSize.Sm))")],"a11y":{"role":"Button","states":["disabled","busy"],"relations":[]},"tags":["action","control"]},
    {"name":"IconButton","module":"ui_kit","summary":"Command-backed icon-only action.","props":[("icon","IconId",True,"",[]),("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("variant","ButtonVariant",False,"Secondary",["Primary","Secondary","Ghost","Danger","GhostDanger"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("shape","IconButtonShape",False,"Square",["Square","Round"]),("size_px","float",False,"0",[]),("notification","bool",False,"false",[]),("notification_tone","ColorToken",False,"Danger",[])],"slots":[],"children":False,"variants":["variant","size","shape","notification"],"defaults":["variant=Secondary","size=Md","disabled=false","shape=Square","size_px=0","notification=false"],"required_a11y":["name"],"keyboard":["Space/Enter activates","Tab focuses"],"states":["default","hover","focus","pressed","disabled","dark","compact","text200"],"examples":[("Settings","let n = icon_button(b, key(\"settings\"), IconButtonProps.make(IconId.make(1u32), \"Settings\", CommandId.make(3u32)))"),("Danger","let n = icon_button(b, key(\"trash\"), IconButtonProps.make(IconId.make(2u32), \"Delete\", CommandId.make(4u32), ButtonVariant.Danger))")],"a11y":{"role":"Button","states":["disabled"],"relations":[]},"tags":["action","icon"]},
    {"name":"Toggle","module":"ui_kit","summary":"Command-backed toggle row.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("checked","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("label_tone","ColorToken",False,"OnSurface",[]),("label_strike","bool",False,"false",[])],"slots":[],"children":False,"variants":[],"defaults":["checked=false","disabled=false","label_tone=OnSurface","label_strike=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","pressed","disabled","checked","dark","compact","text200"],"examples":[("Toggle","let n = toggle(b, key(\"t\"), ToggleProps.make(\"Enabled\", CommandId.make(5u32), true))"),("Disabled","let n = toggle(b, key(\"t\"), ToggleProps.make(\"Locked\", CommandId.make(6u32), false, true))")],"a11y":{"role":"Switch","states":["checked","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Checkbox","module":"ui_kit","summary":"Command-backed checkbox.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("checked","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("label_tone","ColorToken",False,"OnSurface",[]),("label_strike","bool",False,"false",[])],"slots":[],"children":False,"variants":[],"defaults":["checked=false","disabled=false","label_tone=OnSurface","label_strike=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","pressed","disabled","checked","dark","compact","text200"],"examples":[("Checkbox","let n = checkbox(b, key(\"c\"), CheckboxProps.make(\"Remember\", CommandId.make(7u32), true))"),("Disabled","let n = checkbox(b, key(\"c\"), CheckboxProps.make(\"Locked\", CommandId.make(8u32), false, true))")],"a11y":{"role":"Checkbox","states":["checked","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Radio","module":"ui_kit","summary":"Single radio option; RadioGroup coordinates selection.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("selected","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("label_tone","ColorToken",False,"OnSurface",[]),("label_strike","bool",False,"false",[])],"slots":[],"children":False,"variants":[],"defaults":["selected=false","disabled=false","label_tone=OnSurface","label_strike=false"],"required_a11y":["name"],"keyboard":["Space/Enter selects","Tab focuses"],"states":["default","hover","focus","pressed","disabled","selected","dark","compact","text200"],"examples":[("Radio","let n = radio(b, key(\"r\"), RadioProps.make(\"Option A\", CommandId.make(9u32), true))"),("Disabled","let n = radio(b, key(\"r\"), RadioProps.make(\"Locked\", CommandId.make(10u32), false, true))")],"a11y":{"role":"Radio","states":["selected","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"RadioGroup","module":"ui_kit","summary":"Exclusive radio group with one command per option.","props":[("label","string_view",True,"",[]),("options","&[string_view]",True,"",[]),("selected","u32",False,"0",[]),("command_base","CommandId",True,"",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["selected"],"defaults":["selected=0","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter selects","Arrow keys move"],"states":["default","hover","focus","disabled","selected","dark","compact","text200"],"examples":[("Group","let n = radio_group(b, key(\"rg\"), RadioGroupProps.make(\"Choice\", options, 0u32, CommandId.make(20u32)))"),("Disabled","let n = radio_group(b, key(\"rg\"), RadioGroupProps.make(\"Choice\", options, 1u32, CommandId.make(30u32), true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Switch","module":"ui_kit","summary":"Command-backed switch row.","props":[("label","string_view",True,"",[]),("command","CommandId",True,"",[]),("checked","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":["checked=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","pressed","disabled","checked","dark","compact","text200"],"examples":[("On","let n = switch_control(b, key(\"s\"), SwitchProps.make(\"Notifications\", CommandId.make(40u32), true))"),("Off","let n = switch_control(b, key(\"s\"), SwitchProps.make(\"Notifications\", CommandId.make(41u32), false))")],"a11y":{"role":"Switch","states":["checked","disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"Slider","module":"ui_kit","summary":"Command-backed clamped/stepped value slider.","props":[("label","string_view",True,"",[]),("value","float",True,"",[]),("min_value","float",True,"",[]),("max_value","float",True,"",[]),("step","float",True,"",[]),("command","CommandId",True,"",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("value_suffix","string_view",False,"",[]),("signed_value","bool",False,"false",[]),("value_decimals","u8",False,"255",[]),("compact_value","bool",False,"false",[]),("thumb_px","float",False,"0",[])],"slots":[],"children":False,"variants":["value","format"],"defaults":["disabled=false","value_decimals=255","compact_value=false","thumb_px=0"],"required_a11y":["name"],"keyboard":["Arrow keys adjust","Home/End bounds"],"states":["default","hover","focus","disabled","dark","compact","text200"],"examples":[("Slider","let n = slider(b, key(\"sl\"), SliderProps.make(\"Volume\", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(50u32)))"),("Disabled","let n = slider(b, key(\"sl\"), SliderProps.make(\"Volume\", 40.0f, 0.0f, 100.0f, 5.0f, CommandId.make(51u32), true))")],"a11y":{"role":"Slider","states":["disabled"],"relations":[]},"tags":["value","control"]},
    {"name":"SegmentedControl","module":"ui_kit","summary":"Horizontal exclusive segmented options.","props":[("options","&[string_view]",True,"",[]),("selected","u32",False,"0",[]),("command_base","CommandId",True,"",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("height","float",False,"0",[]),("icons","Option<SegmentedIconList>",False,"",[]),("option_test_ids","Option<SegmentedIdList>",False,"",[]),("width","Dim",False,"Auto",[])],"slots":[],"children":False,"variants":["selected","height","width"],"defaults":["selected=0","disabled=false","height=0","width=Auto"],"required_a11y":["name"],"keyboard":["Space/Enter selects","Arrow keys move"],"states":["default","hover","focus","disabled","selected","dark","compact","text200"],"examples":[("Segments","let n = segmented_control(b, key(\"seg\"), SegmentedControlProps.make(options, 0u32, CommandId.make(60u32)))"),("Disabled","let n = segmented_control(b, key(\"seg\"), SegmentedControlProps.make(options, 1u32, CommandId.make(70u32), true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["selection","control"]},
    {"name":"ToggleGroup","module":"ui_kit","summary":"Single or multiple toggle group with one command per option.","props":[("options","&[string_view]",True,"",[]),("selected_mask","u32",False,"0",[]),("command_base","CommandId",True,"",[]),("multiple","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["selected_mask"],"defaults":["selected_mask=0","multiple=false","disabled=false"],"required_a11y":["name"],"keyboard":["Space/Enter toggles","Tab focuses"],"states":["default","hover","focus","disabled","checked","dark","compact","text200"],"examples":[("Group","let n = toggle_group(b, key(\"tg\"), ToggleGroupProps.make(options, 1u32, CommandId.make(80u32)))"),("Multiple","let n = toggle_group(b, key(\"tg\"), ToggleGroupProps.make(options, 3u32, CommandId.make(90u32), true))")],"a11y":{"role":"Group","states":["disabled"],"relations":[]},"tags":["selection","control"]},
]


COMPONENTS += [
    {"name":"TextInput","module":"ui_kit","summary":"Controlled single-line text field over the P2.4 edit core.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("placeholder","string_view",False,"",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("prefix","string_view",False,"",[]),("suffix","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("clearable","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("secure","bool",False,"false",[]),("required","bool",False,"false",[]),("invalid","bool",False,"false",[]),("test_id","string_view",False,"",[]),("leading_icon","u32",False,"0",[]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("label_visible","bool",False,"true",[]),("field_style","Style",False,"zeroed<Style>()",[])],"slots":[],"children":False,"variants":["secure","clearable","invalid"],"defaults":["max_length=0","show_count=false","clearable=false","read_only=false","disabled=false","secure=false","required=false","invalid=false","size=Md","label_visible=true"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","Ctrl+Z/Y undo/redo"],"states":["empty","focus","filled","error","disabled","read-only","secure","clear","count","dark","compact","text200"],"examples":[("Name","let n = text_input(b, key(\"name\"), TextInputProps.make(\"Name\", \"Ada\", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(3u32), \"Type your name\", \"Hint\"))"),("Error","let n = text_input(b, key(\"email\"), TextInputProps.make(\"Email\", \"bad\", CommandId.make(4u32), CommandId.make(5u32), CommandId.make(6u32), \"Email\", \"\", \"Enter a valid email\", \"\", \"\", 64u32, true, false, false, false, false, true, true))")],"a11y":{"role":"TextField","states":["disabled","readonly","required","invalid","secure"],"relations":[]},"tags":["input","form"]},
    {"name":"TextArea","module":"ui_kit","summary":"Multiline controlled text field with newline and wrap support.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("rows","u32",False,"3",[]),("placeholder","string_view",False,"",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("required","bool",False,"false",[]),("invalid","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["rows","invalid"],"defaults":["rows=3","max_length=0","show_count=false","read_only=false","disabled=false","required=false","invalid=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Ctrl+Enter submits","newlines accepted"],"states":["empty","focus","filled","error","disabled","read-only","count","dark","compact","text200"],"examples":[("Notes","let n = text_area(b, key(\"notes\"), TextInputProps.make(\"Notes\", \"Line one\\nLine two\", CommandId.make(10u32), CommandId.make(11u32), CommandId.make(0u32)), 3u32)"),("Error","let n = text_area(b, key(\"notes\"), TextInputProps.make(\"Notes\", \"\", CommandId.make(12u32), CommandId.make(13u32), CommandId.make(0u32), \"\", \"\", \"Required\", \"\", \"\", 0u32, false, false, false, false, false, true, true), 4u32)")],"a11y":{"role":"MultilineTextField","states":["disabled","readonly","required","invalid"],"relations":[]},"tags":["input","form"]},
    {"name":"SearchField","module":"ui_kit","summary":"Search field with prefix and clear command.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("placeholder","string_view",False,"Search",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("field_style","Style",False,"zeroed<Style>()",[])],"slots":[],"children":False,"variants":["clear"],"defaults":["placeholder=Search","clearable=true","max_length=0","show_count=false","size=Md"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","clear command"],"states":["empty","focus","filled","clear","disabled","read-only","dark","compact","text200"],"examples":[("Search","let n = search_field(b, key(\"search\"), TextInputProps.make(\"Search\", \"chemical\", CommandId.make(20u32), CommandId.make(21u32), CommandId.make(22u32), \"Search\"))"),("Empty","let n = search_field(b, key(\"search\"), TextInputProps.make(\"Search\", \"\", CommandId.make(23u32), CommandId.make(24u32), CommandId.make(25u32), \"Search docs\"))")],"a11y":{"role":"SearchBox","states":["disabled","readonly"],"relations":[]},"tags":["input","search"]},
    {"name":"PasswordField","module":"ui_kit","summary":"Secure text field; values are always redacted.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("placeholder","string_view",False,"Password",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("max_length","u32",False,"0",[]),("show_count","bool",False,"false",[]),("read_only","bool",False,"false",[]),("disabled","bool",False,"false",[]),("required","bool",False,"false",[]),("invalid","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["invalid"],"defaults":["secure=true","placeholder=Password","max_length=0","show_count=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","secure redaction"],"states":["empty","focus","filled","error","disabled","read-only","secure","dark","compact","text200"],"examples":[("Password","let n = password_field(b, key(\"password\"), TextInputProps.make(\"Password\", \"hunter2\", CommandId.make(30u32), CommandId.make(31u32), CommandId.make(0u32), \"Password\"))"),("Required","let n = password_field(b, key(\"password\"), TextInputProps.make(\"Password\", \"\", CommandId.make(32u32), CommandId.make(33u32), CommandId.make(0u32), \"Password\", \"\", \"Required\", \"\", \"\", 0u32, false, false, false, false, false, true, false))")],"a11y":{"role":"TextField","states":["disabled","readonly","required","invalid","secure"],"relations":[]},"tags":["input","form","secure"]},
    {"name":"NumberField","module":"ui_kit","summary":"Numeric text field with min/max/step validation metadata.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("command","CommandId",True,"",[]),("change_command","CommandId",True,"",[]),("clear_command","CommandId",True,"",[]),("min_value","float",True,"",[]),("max_value","float",True,"",[]),("step","float",True,"",[]),("placeholder","string_view",False,"0",[]),("hint","string_view",False,"",[]),("error","string_view",False,"",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("read_only","bool",False,"false",[]),("required","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["invalid"],"defaults":["placeholder=0","invalid=false","disabled=false","read_only=false","required=false"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits","Arrow/Home/End after commit"],"states":["empty","focus","filled","error","disabled","read-only","number-invalid","dark","compact","text200"],"examples":[("Count","let n = number_field(b, key(\"count\"), NumberFieldProps.make(TextInputProps.make(\"Count\", \"42\", CommandId.make(40u32), CommandId.make(41u32), CommandId.make(0u32), \"0\"), 0.0f, 100.0f, 1.0f))"),("Invalid","let n = number_field(b, key(\"count\"), NumberFieldProps.make(TextInputProps.make(\"Count\", \"abc\", CommandId.make(42u32), CommandId.make(43u32), CommandId.make(0u32), \"0\"), 0.0f, 100.0f, 1.0f, true))")],"a11y":{"role":"Spinbutton","states":["disabled","readonly","required","invalid"],"relations":[]},"tags":["input","number","form"]},
]


COMPONENTS += [
    {"name":"Form","module":"ui_kit","summary":"Form container with title, description, body slot and Role.Form semantics.","props":[("title","string_view",True,"",[]),("description","string_view",False,"",[]),("surface","bool",False,"true",[]),("disabled","bool",False,"false",[]),("read_only","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"body","required":False,"description":"fields, sections, summary and actions"}],"children":False,"variants":["surface","disabled","read-only"],"defaults":["surface=true","disabled=false","read_only=false"],"required_a11y":["name"],"keyboard":["Tab focuses fields","Enter submits the focused field"],"states":["default","error","disabled","read-only","dark","compact","text200"],"examples":[("Form","let f = form(b, key_of(\"form\", 1u64), FormProps.make(\"Profile\", \"Update your details\"))"),("Plain","let f = form(b, key_of(\"form\", 2u64), FormProps.make(\"Filters\", \"\", false))")],"a11y":{"role":"Form","states":["disabled","readonly"],"relations":["labelled_by","described_by"]},"tags":["form","container"]},
    {"name":"FormSection","module":"ui_kit","summary":"Titled form section that groups related fields with Role.Group semantics.","props":[("title","string_view",True,"",[]),("description","string_view",False,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":True,"variants":["description"],"defaults":[],"required_a11y":["name"],"keyboard":[],"states":["default","dark","compact","text200"],"examples":[("Identity","let s = form_section(b, key_of(\"identity\", 1u64), FormSectionProps.make(\"Identity\", \"Public profile fields\"))")],"a11y":{"role":"Group","states":[],"relations":["labelled_by","described_by"]},"tags":["form","section","container"]},
    {"name":"FormField","module":"ui_kit","summary":"Text-input field composition with required/optional marker, help/error text, autofocus intent and label/description relations.","props":[("input","TextInputProps",True,"",[]),("optional","bool",False,"false",[]),("autofocus","bool",False,"false",[]),("multiline","bool",False,"false",[]),("rows","u32",False,"3",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["required","optional","invalid","disabled","read-only","multiline","autofocus"],"defaults":["optional=false","autofocus=false","multiline=false","rows=3"],"required_a11y":["name"],"keyboard":["Tab focuses","Enter submits (Ctrl+Enter for multiline)"],"states":["default","required","optional","error","disabled","read-only","multiline","dark","compact","text200"],"examples":[("Required","let f = form_field(b, key(\"name\"), FormFieldProps.make(TextInputProps.make(\"Display name\", \"Ada\", CommandId.make(1u32), CommandId.make(2u32), CommandId.make(0u32), \"\", \"Visible to teammates\"), false, true))"),("Optional","let f = form_field(b, key(\"role\"), FormFieldProps.make(TextInputProps.make(\"Role\", \"Engineer\", CommandId.make(3u32), CommandId.make(4u32), CommandId.make(0u32)), true))")],"a11y":{"role":"Group","states":["disabled","readonly","required","invalid"],"relations":["labelled_by","described_by"]},"tags":["form","input","field"]},
    {"name":"FormActions","module":"ui_kit","summary":"Submit/cancel command row for a form with disabled states and alignment.","props":[("submit_label","string_view",True,"",[]),("submit_command","CommandId",True,"",[]),("cancel_label","string_view",False,"Cancel",[]),("cancel_command","CommandId",True,"",[]),("submit_disabled","bool",False,"false",[]),("cancel_disabled","bool",False,"false",[]),("submit_variant","ButtonVariant",False,"Primary",["Primary","Secondary","Ghost","Danger"]),("align","Justify",False,"End",["Start","Center","End","SpaceBetween","SpaceAround","SpaceEvenly"]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["submit_variant","align"],"defaults":["cancel_label=Cancel","submit_disabled=false","cancel_disabled=false","submit_variant=Primary","align=End"],"required_a11y":["name"],"keyboard":["Tab focuses actions","Space/Enter activates"],"states":["default","disabled","dark","compact","text200"],"examples":[("Save","let a = form_actions(b, key(\"actions\"), FormActionsProps.make(\"Save\", CommandId.make(10u32), CommandId.make(11u32), \"Cancel\"))"),("Destructive","let a = form_actions(b, key(\"actions\"), FormActionsProps.make(\"Delete\", CommandId.make(12u32), CommandId.make(13u32), \"Keep\", false, false, ButtonVariant.Danger))")],"a11y":{"role":"Toolbar","states":["disabled"],"relations":[]},"tags":["form","action"]},
    {"name":"FormErrorSummary","module":"ui_kit","summary":"Dismissible validation summary that reuses Alert and lists each field error with an optional focus command.","props":[("errors","&[FormError]",True,"",[]),("title","string_view",False,"Please fix the following errors",[]),("body","string_view",False,"",[]),("close_command","CommandId",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["errors","dismiss"],"defaults":["title=Please fix the following errors","body="],"required_a11y":["name"],"keyboard":["Tab focuses error rows","Enter focuses the field (when command set)","Escape/close command dismisses"],"states":["empty","errors","dismiss","dark","compact","text200"],"examples":[("Errors","let s = form_error_summary(b, key(\"errors\"), FormErrorSummaryProps.make(errors, CommandId.make(0u32)))"),("Dismiss","let s = form_error_summary(b, key(\"errors\"), FormErrorSummaryProps.make(errors, CommandId.make(20u32), \"Fix these fields\"))")],"a11y":{"role":"Alert","states":["live"],"relations":["described_by"]},"tags":["form","error","validation","alert"]},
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


COMPONENTS += [
    {"name":"Grid","module":"ui_kit","summary":"Token-gap grid layout with fixed/fractional/auto tracks.","props":[("columns","&[GridTrack]",True,"",[]),("rows","&[GridTrack]",True,"",[]),("gap","Space",False,"SM",[]),("test_id","string_view",False,"",[])],"slots":[],"children":True,"variants":["columns","rows"],"defaults":["gap=SM"],"required_a11y":[],"keyboard":[],"states":["default","compact","dark","text200"],"examples":[("Grid","let n = layout_grid(b, key(\"grid\"), GridProps.make(cols, rows))")],"a11y":{"role":"Grid","states":[],"relations":[]},"tags":["layout"]},
    {"name":"Wrap","module":"ui_kit","summary":"Wrapping layout row with token gap and alignment.","props":[("gap","Space",False,"SM",[]),("align","Align",False,"Start",[]),("test_id","string_view",False,"",[])],"slots":[],"children":True,"variants":["align"],"defaults":["gap=SM","align=Start"],"required_a11y":[],"keyboard":[],"states":["default","compact","dark","text200"],"examples":[("Wrap","let n = layout_wrap(b, key(\"wrap\"), WrapProps.make())")],"a11y":{"role":"Group","states":[],"relations":[]},"tags":["layout"]},
    {"name":"SplitPane","module":"ui_kit","summary":"Controlled two-pane split with keyboard/pointer ratio helper and minimum sizes.","props":[("axis","SplitAxis",True,"",[]),("ratio","float",True,"",[]),("command","CommandId",True,"",[]),("min_ratio","float",False,"0.2",[]),("max_ratio","float",False,"0.8",[]),("step","float",False,"0.05",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"first","required":False,"description":"first pane"},{"name":"second","required":False,"description":"second pane"}],"children":False,"variants":["axis"],"defaults":["min_ratio=0.2","max_ratio=0.8","step=0.05"],"required_a11y":[],"keyboard":["Arrow keys adjust ratio","Home/End bounds"],"states":["horizontal","vertical","min","max","dark","compact","text200"],"examples":[("Split","let s = split_pane(b, key(\"split\"), SplitPaneProps.make(SplitAxis.Horizontal, 0.5f, CommandId.make(1u32)))")],"a11y":{"role":"Separator","states":[],"relations":[]},"tags":["layout","split"]},
    {"name":"Sidebar","module":"ui_kit","summary":"Collapsible sectioned navigation with active/disabled items and keyboard navigation.","props":[("collapsed","bool",True,"",[]),("sections","&[SidebarSection]",True,"",[]),("toggle_command","CommandId",True,"",[]),("width","float",False,"220",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["collapsed"],"defaults":["width=220"],"required_a11y":["name"],"keyboard":["Arrow keys move","Enter selects","toggle command"],"states":["expanded","collapsed","active","disabled","dark","compact","text200"],"examples":[("Sidebar","let s = sidebar(b, key(\"sidebar\"), SidebarProps.make(false, sections, CommandId.make(2u32)))"),("Collapsed","let s = sidebar(b, key(\"sidebar\"), SidebarProps.make(true, sections, CommandId.make(3u32)))")],"a11y":{"role":"Navigation","states":["disabled","selected"],"relations":[]},"tags":["navigation","sidebar"]},
    {"name":"Shell","module":"ui_kit","summary":"Responsive page shell with header, nav, content, aside and footer slots.","props":[("title","string_view",True,"",[]),("sidebar_collapsed","bool",False,"false",[]),("show_aside","bool",False,"true",[]),("test_id","string_view",False,"",[])],"slots":[{"name":"header","required":False,"description":"header"},{"name":"nav","required":False,"description":"navigation"},{"name":"content","required":False,"description":"main content"},{"name":"aside","required":False,"description":"aside"},{"name":"footer","required":False,"description":"footer"}],"children":False,"variants":["sidebar_collapsed","show_aside"],"defaults":["sidebar_collapsed=false","show_aside=true"],"required_a11y":["name"],"keyboard":[],"states":["640","1024","1440","dark","compact","text200"],"examples":[("Shell","let s = shell(b, key(\"shell\"), ShellProps.make(\"App\"))")],"a11y":{"role":"Main","states":[],"relations":[]},"tags":["layout","navigation","shell"]},
    {"name":"Tabs","module":"ui_kit","summary":"Controlled tabs with badges, wrap/overflow behavior and arrow/Home/End selection.","props":[("selected","u32",True,"",[]),("items","&[TabItem]",True,"",[]),("test_id","string_view",False,"",[]),("variant","TabVariant",False,"Underline",["Underline","Pill"])],"slots":[],"children":False,"variants":["selected","variant"],"defaults":["variant=Underline"],"required_a11y":["name"],"keyboard":["Left/Right move","Home/End bounds","Enter selects"],"states":["default","selected","disabled","badge","overflow","dark","compact","text200"],"examples":[("Tabs","let n = tabs(b, key(\"tabs\"), TabsProps.make(0u32, tabs_list))")],"a11y":{"role":"Tab","states":["selected","disabled"],"relations":[]},"tags":["navigation","tabs"]},
    {"name":"Navbar","module":"ui_kit","summary":"Responsive top navigation with active/disabled links.","props":[("title","string_view",True,"",[]),("items","&[NavItem]",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["active"],"defaults":[],"required_a11y":["name"],"keyboard":["Tab focuses links"],"states":["640","1024","1440","active","disabled","dark","compact","text200"],"examples":[("Navbar","let n = navbar(b, key(\"nav\"), NavbarProps.make(\"App\", items))")],"a11y":{"role":"Navigation","states":["disabled","selected"],"relations":[]},"tags":["navigation"]},
    {"name":"Breadcrumb","module":"ui_kit","summary":"Breadcrumb trail with max-item truncation and ellipsis.","props":[("items","&[Crumb]",True,"",[]),("max_items","u32",False,"4",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["max_items"],"defaults":["max_items=4"],"required_a11y":["name"],"keyboard":["Tab focuses crumbs"],"states":["full","truncated","ellipsis","dark","compact","text200"],"examples":[("Breadcrumb","let n = breadcrumb(b, key(\"crumbs\"), BreadcrumbProps.make(items, 3u32))")],"a11y":{"role":"Navigation","states":[],"relations":[]},"tags":["navigation","breadcrumb"]},
    {"name":"Pagination","module":"ui_kit","summary":"Bounded page navigation with previous/next and numbered page commands.","props":[("page","u32",True,"",[]),("page_count","u32",True,"",[]),("command_base","CommandId",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["page"],"defaults":[],"required_a11y":["name"],"keyboard":["Tab focuses pages","Enter selects"],"states":["first","middle","last","disabled","dark","compact","text200"],"examples":[("Pagination","let n = pagination(b, key(\"pages\"), PaginationProps.make(2u32, 20u32, CommandId.make(4u32)))")],"a11y":{"role":"Navigation","states":["disabled","selected"],"relations":[]},"tags":["navigation","pagination"]},
    {"name":"Toolbar","module":"ui_kit","summary":"Wrapping command toolbar with disabled actions.","props":[("items","&[ToolbarItem]",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":[],"required_a11y":["name"],"keyboard":["Tab focuses actions","Enter activates"],"states":["default","disabled","wrap","dark","compact","text200"],"examples":[("Toolbar","let n = toolbar(b, key(\"toolbar\"), ToolbarProps.make(items))")],"a11y":{"role":"Toolbar","states":["disabled"],"relations":[]},"tags":["navigation","toolbar"]},
    {"name":"StatusBar","module":"ui_kit","summary":"Compact status strip with live-region semantics and justify/spacer support.","props":[("items","&[StatusItem]",True,"",[]),("test_id","string_view",False,"",[]),("justify","Justify",False,"Start",["Start","Center","End","SpaceBetween","SpaceAround","SpaceEvenly"]),("height","float",False,"28",[]),("padding_x","float",False,"24",[]),("top_border_only","bool",False,"true",[])],"slots":[],"children":False,"variants":["justify"],"defaults":["justify=Start","height=28","padding_x=24","top_border_only=true"],"required_a11y":["name"],"keyboard":[],"states":["default","dark","compact","text200"],"examples":[("StatusBar","let n = status_bar(b, key(\"status\"), StatusBarProps.make(items))")],"a11y":{"role":"Status","states":["live"],"relations":[]},"tags":["navigation","status"]},
]


COMPONENTS += [
    {"name":"VirtualList","module":"ui_kit","summary":"Fixed or variable-height virtual list; only visible plus overscan items are built.","props":[("row_height","float",True,"",[]),("viewport_height","float",True,"",[]),("offset_y","float",True,"",[]),("selected","u32",False,"0",[]),("overscan","u32",False,"2",[]),("variable","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["fixed","variable"],"defaults":["selected=0","overscan=2","variable=false"],"required_a11y":["name"],"keyboard":["Arrow/Home/End row navigation app-controlled"],"states":["fixed","variable","overscan","selected","100k","dark","compact","text200"],"examples":[("Virtual list","let n = virtual_list_view(b, key(\"list\"), source, VirtualListProps.make(28.0f, 320.0f, offset))")],"a11y":{"role":"List","states":["selected"],"relations":[]},"tags":["data","virtual"]},
    {"name":"Table","module":"ui_kit","summary":"Virtualized table with sticky header, columns, sort/filter source hooks, selection and horizontal/vertical scroll offsets.","props":[("columns","&[DataColumn]",True,"",[]),("row_height","float",False,"32",[]),("header_height","float",False,"32",[]),("viewport_height","float",False,"320",[]),("offset_y","float",False,"0",[]),("offset_x","float",False,"0",[]),("selected","u32",False,"0",[]),("overscan","u32",False,"2",[]),("test_id","string_view",False,"",[]),("row_background","ColorToken",False,"SurfaceRaised",[])],"slots":[],"children":False,"variants":["sort","filter","selected"],"defaults":["row_height=32","header_height=32","viewport_height=320","offset_y=0","offset_x=0","selected=0","overscan=2"],"required_a11y":["name"],"keyboard":["app-controlled row navigation"],"states":["100k","sticky-header","scroll","sort","filter","selected","empty","loading","dark","compact","text200"],"examples":[("Table","let n = table_view(b, key(\"table\"), source, TableProps.make(columns))")],"a11y":{"role":"Table","states":["selected"],"relations":[]},"tags":["data","table","virtual"]},
    {"name":"Tree","module":"ui_kit","summary":"Virtualized flattened tree rows with expand/collapse source state and selection.","props":[("row_height","float",False,"28",[]),("viewport_height","float",False,"320",[]),("offset_y","float",False,"0",[]),("selected","u32",False,"0",[]),("overscan","u32",False,"2",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["expanded"],"defaults":["row_height=28","viewport_height=320","offset_y=0","selected=0","overscan=2"],"required_a11y":["name"],"keyboard":["app-controlled expand/collapse and row navigation"],"states":["10k","100k","expanded","collapsed","selected","dark","compact","text200"],"examples":[("Tree","let n = tree_view(b, key(\"tree\"), source, TreeProps.make())")],"a11y":{"role":"Tree","states":["expanded","selected"],"relations":[]},"tags":["data","tree","virtual"]},
]

COMPONENTS += [
    {"name":"Calendar","module":"ui_kit","summary":"Month grid with weekday headers, selected/today/outside-month cells, min/max bounds and controlled keyboard navigation helpers.","props":[("month","UiDate",True,"",[]),("selected","UiDate",True,"",[]),("today","UiDate",True,"",[]),("min_date","UiDate",True,"",[]),("max_date","UiDate",True,"",[]),("command_base","CommandId",True,"",[]),("prev_command","CommandId",True,"",[]),("next_command","CommandId",True,"",[]),("show_outside","bool",False,"true",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["selected","today","outside-month","invalid"],"defaults":["show_outside=true","invalid=false","disabled=false"],"required_a11y":["name"],"keyboard":["Arrow keys move by day/week","Home/End start/end of week","PageUp/PageDown previous/next month","Enter selects the focused day"],"states":["default","selected","today","outside-month","min","max","invalid","disabled","dark","compact","text200"],"examples":[("Month","let n = calendar(b, key(\"cal\"), CalendarProps.make(month, selected, today, min_date, max_date, CommandId.make(100u32), CommandId.make(200u32), CommandId.make(201u32)))"),("Bounded","let n = calendar(b, key(\"cal\"), CalendarProps.make(month, selected, today, min_date, max_date, CommandId.make(110u32), CommandId.make(210u32), CommandId.make(211u32), false, false, true))")],"a11y":{"role":"Group","states":["disabled","selected","invalid"],"relations":[]},"tags":["date","calendar","picker"]},
    {"name":"DatePicker","module":"ui_kit","summary":"Controlled date field with an anchored calendar popover, ISO value and UTC-only civil date model.","props":[("label","string_view",True,"",[]),("value","UiDate",True,"",[]),("month","UiDate",True,"",[]),("open","bool",True,"",[]),("min_date","UiDate",True,"",[]),("max_date","UiDate",True,"",[]),("command_base","CommandId",True,"",[]),("prev_command","CommandId",True,"",[]),("next_command","CommandId",True,"",[]),("open_command","CommandId",True,"",[]),("close_command","CommandId",True,"",[]),("show_outside","bool",False,"true",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["open","invalid","disabled"],"defaults":["show_outside=true","invalid=false","disabled=false"],"required_a11y":["name"],"keyboard":["Enter/Space opens","Escape closes","Calendar arrows/Home/End/PageUp/PageDown"],"states":["closed","open","selected","invalid","disabled","dark","compact","text200"],"examples":[("Date","let n = date_picker(b, key(\"date\"), DatePickerProps.make(\"Start date\", value, month, true, min_date, max_date, CommandId.make(300u32), CommandId.make(400u32), CommandId.make(401u32), CommandId.make(402u32), CommandId.make(403u32)))"),("Invalid","let n = date_picker(b, key(\"date\"), DatePickerProps.make(\"Start date\", value, month, false, min_date, max_date, CommandId.make(310u32), CommandId.make(410u32), CommandId.make(411u32), CommandId.make(412u32), CommandId.make(413u32), true, true, false))")],"a11y":{"role":"Button","states":["disabled","invalid"],"relations":[]},"tags":["date","picker","popover"]},
    {"name":"DateRangePicker","module":"ui_kit","summary":"Controlled start/end range panel with order validation, preview hover and open/apply/cancel commands.","props":[("label","string_view",True,"",[]),("start","UiDate",True,"",[]),("end","UiDate",True,"",[]),("hover","UiDate",True,"",[]),("month","UiDate",True,"",[]),("open","bool",True,"",[]),("min_date","UiDate",True,"",[]),("max_date","UiDate",True,"",[]),("command_base","CommandId",True,"",[]),("prev_command","CommandId",True,"",[]),("next_command","CommandId",True,"",[]),("open_command","CommandId",True,"",[]),("apply_command","CommandId",True,"",[]),("cancel_command","CommandId",True,"",[]),("show_outside","bool",False,"true",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["open","start","end","hover","invalid"],"defaults":["show_outside=true","invalid=false","disabled=false"],"required_a11y":["name"],"keyboard":["Arrow keys move days","Home/End week bounds","PageUp/PageDown month","Apply requires start <= end"],"states":["closed","open","start","end","in-range","hover-preview","invalid-order","disabled","dark","compact","text200"],"examples":[("Range","let n = date_range_picker(b, key(\"range\"), DateRangePickerProps.make(\"Date range\", start, end, hover, month, true, min_date, max_date, CommandId.make(500u32), CommandId.make(600u32), CommandId.make(601u32), CommandId.make(602u32), CommandId.make(603u32), CommandId.make(604u32)))"),("Invalid","let n = date_range_picker(b, key(\"range\"), DateRangePickerProps.make(\"Date range\", end, start, hover, month, true, min_date, max_date, CommandId.make(510u32), CommandId.make(610u32), CommandId.make(611u32), CommandId.make(612u32), CommandId.make(613u32), CommandId.make(614u32)))")],"a11y":{"role":"Group","states":["disabled","invalid"],"relations":[]},"tags":["date","range","picker","dashboard"]},
    {"name":"TimePicker","module":"ui_kit","summary":"Controlled hour/minute picker with 12/24-hour display, minute step, fixed UTC offset and validation.","props":[("label","string_view",True,"",[]),("value","UiTime",True,"",[]),("format","TimeFormat",True,"",["H12","H24"]),("minute_step","u8",True,"",[]),("offset_minutes","i32",True,"",[]),("open","bool",True,"",[]),("command_base","CommandId",True,"",[]),("open_command","CommandId",True,"",[]),("close_command","CommandId",True,"",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["format","minute_step","offset"],"defaults":["invalid=false","disabled=false"],"required_a11y":["name"],"keyboard":["Enter/Space opens","Escape closes","Hour/minute cells are focusable buttons"],"states":["closed","open","h12","h24","utc","fixed-offset","invalid-step","disabled","dark","compact","text200"],"examples":[("24-hour","let n = time_picker(b, key(\"time\"), TimePickerProps.make(\"Start time\", value, TimeFormat.H24, 15u8, 0i32, true, CommandId.make(700u32), CommandId.make(701u32), CommandId.make(702u32)))"),("12-hour offset","let n = time_picker(b, key(\"time\"), TimePickerProps.make(\"Start time\", value, TimeFormat.H12, 30u8, 330i32, false, CommandId.make(710u32), CommandId.make(711u32), CommandId.make(712u32)))")],"a11y":{"role":"Group","states":["disabled","invalid"],"relations":[]},"tags":["time","picker","utc"]},
    {"name":"ColorPicker","module":"ui_kit","summary":"Token swatches plus a controlled custom #RRGGBB/rgb() field with parse validation and command dispatch.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("selected_token","i32",True,"",[]),("tokens","&[ColorToken]",True,"",[]),("command_base","CommandId",True,"",[]),("input","TextInputProps",True,"",[]),("invalid","bool",False,"false",[]),("disabled","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["token","custom","invalid"],"defaults":["invalid=false","disabled=false"],"required_a11y":["name"],"keyboard":["Tab focuses swatches and input","Enter/Space selects a swatch","Input accepts hex/rgb text"],"states":["token","custom","selected","invalid","disabled","dark","compact","text200"],"examples":[("Tokens","let n = color_picker(b, key(\"color\"), ColorPickerProps.make(\"Accent\", \"\", 0i32, tokens, CommandId.make(800u32), input))"),("Custom","let n = color_picker(b, key(\"color\"), ColorPickerProps.make(\"Accent\", \"#1D4ED8\", -1i32, tokens, CommandId.make(810u32), input, false, false))")],"a11y":{"role":"Group","states":["disabled","invalid","selected"],"relations":[]},"tags":["color","picker","token","form"]},
]


def q(v):
    return json.dumps(v)

def vec_str(items):
    if not items:
        return "vector<string_view>()"
    return "vector<string_view>(&[" + ",".join(q(x) for x in items) + "])"

COMPONENTS += [
    {"name":"Alert","module":"ui_kit","summary":"Inline alert with tone, variant, icon, action and dismiss command.","props":[("title","string_view",True,"",[]),("action_command","CommandId",True,"",[]),("close_command","CommandId",True,"",[]),("body","string_view",False,"",[]),("tone","FeedbackTone",False,"Info",["Neutral","Info","Success","Warning","Danger"]),("variant","FeedbackVariant",False,"Soft",["Soft","Outline"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("icon","string_view",False,"",[]),("action_label","string_view",False,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone","variant","size"],"defaults":["tone=Info","variant=Soft","size=Md"],"required_a11y":["name"],"keyboard":["Tab focuses action/close","Enter/Space activates"],"states":["info","success","warning","danger","soft","outline","action","dismiss","dark","compact","text200"],"examples":[("Success","let n = alert(b, key(\"alert\"), AlertProps.make(\"Saved\", CommandId.make(1u32), CommandId.make(2u32), \"All changes saved\", FeedbackTone.Success, FeedbackVariant.Soft, ControlSize.Md, \"✓\", \"Undo\"))"),("Danger","let n = alert(b, key(\"alert\"), AlertProps.make(\"Failed\", CommandId.make(3u32), CommandId.make(4u32), \"Retry the request\", FeedbackTone.Danger, FeedbackVariant.Outline, ControlSize.Sm, \"!\", \"Retry\"))")],"a11y":{"role":"Alert","states":["live"],"relations":[]},"tags":["feedback","status","alert"]},
    {"name":"Callout","module":"ui_kit","summary":"Non-modal callout for contextual guidance with tone and variant.","props":[("title","string_view",True,"",[]),("body","string_view",False,"",[]),("tone","FeedbackTone",False,"Neutral",["Neutral","Info","Success","Warning","Danger"]),("variant","FeedbackVariant",False,"Soft",["Soft","Outline"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("icon","string_view",False,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone","variant","size"],"defaults":["tone=Neutral","variant=Soft","size=Md"],"required_a11y":["name"],"keyboard":[],"states":["neutral","info","success","warning","danger","soft","outline","dark","compact","text200"],"examples":[("Info","let n = callout(b, key(\"callout\"), CalloutProps.make(\"Tip\", \"Use keyboard shortcuts\", FeedbackTone.Info))"),("Warning","let n = callout(b, key(\"callout\"), CalloutProps.make(\"Careful\", \"This cannot be undone\", FeedbackTone.Warning, FeedbackVariant.Outline, ControlSize.Sm, \"!\"))")],"a11y":{"role":"Status","states":["live"],"relations":[]},"tags":["feedback","status","callout"]},
    {"name":"ProgressBar","module":"ui_kit","summary":"Determinate or indeterminate progress bar with value and busy semantics.","props":[("value","float",False,"0",[]),("max_value","float",False,"100",[]),("indeterminate","bool",False,"false",[]),("label","string_view",False,"Progress",[]),("value_label","string_view",False,"",[]),("show_value","bool",False,"true",[]),("tone","FeedbackTone",False,"Info",["Neutral","Info","Success","Warning","Danger"]),("height","float",False,"8",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone","indeterminate"],"defaults":["value=0","max_value=100","indeterminate=false","show_value=true","tone=Info","height=8"],"required_a11y":["name"],"keyboard":[],"states":["determinate","indeterminate","zero","complete","dark","compact","text200"],"examples":[("Determinate","let n = progress_bar(b, key(\"progress\"), ProgressBarProps.make(40.0f, 100.0f, false, \"Upload\"))"),("Indeterminate","let n = progress_bar(b, key(\"progress\"), ProgressBarProps.make(0.0f, 100.0f, true, \"Syncing\", \"\", false))")],"a11y":{"role":"ProgressBar","states":["busy"],"relations":[]},"tags":["feedback","status","progress"]},
    {"name":"Spinner","module":"ui_kit","summary":"Indeterminate loading spinner; rotation stops under reduced-motion.","props":[("size","float",False,"24",[]),("label","string_view",False,"Loading",[]),("tone","FeedbackTone",False,"Info",["Neutral","Info","Success","Warning","Danger"]),("animated","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["size","tone","animated"],"defaults":["size=24","label=Loading","tone=Info","animated=false"],"required_a11y":["name"],"keyboard":[],"states":["animated","reduced-motion","dark","compact","text200"],"examples":[("Loading","let n = spinner(b, key(\"spinner\"), SpinnerProps.make(24.0f, \"Loading\"))"),("Static","let n = spinner(b, key(\"spinner\"), SpinnerProps.make(16.0f, \"Syncing\", FeedbackTone.Neutral, false))")],"a11y":{"role":"ProgressBar","states":["busy"],"relations":[]},"tags":["feedback","loading","spinner"]},
    {"name":"EmptyState","module":"ui_kit","summary":"Centered empty-state card with icon, copy and optional action.","props":[("title","string_view",True,"",[]),("action_command","CommandId",True,"",[]),("body","string_view",False,"",[]),("icon","string_view",False,"○",[]),("action_label","string_view",False,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["icon","action"],"defaults":["icon=○"],"required_a11y":["name"],"keyboard":["Tab focuses action","Enter/Space activates"],"states":["empty","action","dark","compact","text200"],"examples":[("Empty","let n = empty_state(b, key(\"empty\"), EmptyStateProps.make(\"No results\", CommandId.make(5u32), \"Try another search\", \"○\", \"Reset\"))"),("No action","let n = empty_state(b, key(\"empty\"), EmptyStateProps.make(\"No data\", CommandId.make(0u32)))")],"a11y":{"role":"Status","states":[],"relations":[]},"tags":["feedback","empty","status"]},
    {"name":"ErrorState","module":"ui_kit","summary":"Error card with details and retry action; assertive live region.","props":[("title","string_view",True,"",[]),("retry_command","CommandId",True,"",[]),("body","string_view",False,"",[]),("details","string_view",False,"",[]),("retry_label","string_view",False,"Retry",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["details","retry"],"defaults":["retry_label=Retry"],"required_a11y":["name"],"keyboard":["Tab focuses retry","Enter/Space activates"],"states":["error","details","retry","dark","compact","text200"],"examples":[("Error","let n = error_state(b, key(\"error\"), ErrorStateProps.make(\"Request failed\", CommandId.make(6u32), \"Check your connection\", \"HTTP 503\"))"),("No retry","let n = error_state(b, key(\"error\"), ErrorStateProps.make(\"Unavailable\", CommandId.make(0u32), \"Try again later\"))")],"a11y":{"role":"Alert","states":["live"],"relations":[]},"tags":["feedback","error","status"]},
    {"name":"Stat","module":"ui_kit","summary":"Label/value/delta metric with semantic value and delta tone.","props":[("label","string_view",True,"",[]),("value","string_view",True,"",[]),("delta","string_view",False,"",[]),("delta_tone","StatDeltaTone",False,"Neutral",["Neutral","Positive","Negative"]),("size","ControlSize",False,"Md",["Sm","Md","Lg"]),("test_id","string_view",False,"",[]),("unit","string_view",False,"",[])],"slots":[],"children":False,"variants":["delta_tone","size"],"defaults":["delta_tone=Neutral","size=Md"],"required_a11y":["name"],"keyboard":[],"states":["neutral","positive","negative","sm","md","lg","dark","compact","text200"],"examples":[("Revenue","let n = stat(b, key(\"stat\"), StatProps.make(\"Revenue\", \"$42k\", \"+12%\", StatDeltaTone.Positive))"),("Negative","let n = stat(b, key(\"stat\"), StatProps.make(\"Churn\", \"2.4%\", \"+0.3%\", StatDeltaTone.Negative, ControlSize.Sm))")],"a11y":{"role":"Status","states":[],"relations":[]},"tags":["feedback","status","metric"]},
    {"name":"Kbd","module":"ui_kit","summary":"Keyboard shortcut keycap text.","props":[("text","string_view",True,"",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":[],"defaults":[],"required_a11y":["name"],"keyboard":[],"states":["default","dark","compact","text200"],"examples":[("Shortcut","let n = kbd(b, key(\"kbd\"), KbdProps.make(\"Ctrl + K\"))"),("Escape","let n = kbd(b, key(\"kbd\"), KbdProps.make(\"Esc\"))")],"a11y":{"role":"Text","states":[],"relations":[]},"tags":["feedback","keyboard"]},
    {"name":"StatusDot","module":"ui_kit","summary":"Tone-colored status dot with optional label and pulse.","props":[("tone","FeedbackTone",True,"Neutral",["Neutral","Info","Success","Warning","Danger"]),("label","string_view",True,"",[]),("pulse","bool",False,"false",[]),("test_id","string_view",False,"",[])],"slots":[],"children":False,"variants":["tone","pulse"],"defaults":["tone=Neutral","pulse=false"],"required_a11y":["name"],"keyboard":[],"states":["neutral","info","success","warning","danger","pulse","reduced-motion","dark","compact","text200"],"examples":[("Online","let n = status_dot(b, key(\"dot\"), StatusDotProps.make(FeedbackTone.Success, \"Online\"))"),("Warning","let n = status_dot(b, key(\"dot\"), StatusDotProps.make(FeedbackTone.Warning, \"Degraded\", true))")],"a11y":{"role":"Status","states":["live"],"relations":[]},"tags":["feedback","status","indicator"]},
]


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
        do, dont = guidance_for(c)
        items.append({
            "name": c["name"], "module": c["module"], "summary": c["summary"],
            "docs": f"lang/docs/ui/components/{slug(c['name'])}.md",
            "do": do, "dont": dont,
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

# ---------------------------------------------------------------------------
# P5.8 agent documentation generation.
#
# `catalog.json` is the machine source of truth (props/examples/a11y). The
# generated llms.txt, catalog.generated.md and components/<slug>.md files are derived
# from it; no prop, example, or score is invented here. `.agents/skills/ui/SKILL.md`
# is hand-written (it is a guide, not a component dump) and is intentionally not
# in `outputs()`.
# ---------------------------------------------------------------------------

DOCS = ROOT / "lang/docs/ui/components"
DOC_MARKER = "<!-- generated by scripts/ui_catalog.py; do not edit by hand -->"

APPS = [
    ("Settings", "lang/examples/ui_settings", "Sidebar/search settings app, profile + appearance + sessions"),
    ("Analytics dashboard", "lang/examples/ui_dashboard", "Responsive KPIs, charts, virtualized sortable table"),
    ("Chat", "lang/examples/ui_chat", "Workspace/channels, 10k message list, composer, threads"),
    ("Media library", "lang/examples/ui_media", "Album grid, 10k playlist, now-playing, CPU visualizer"),
]

# Curated implementation guidance. It is advice about how to use the real
# component, never a claim about a prop that the catalog does not list.
GUIDANCE = {
    "Button": (
        ["Use one primary action per surface; make it the default `Enter` target.",
         "Set `disabled`/`loading` from model state; command dispatch stays in `update`.",
         "Keep the label a verb (`Save`, `Delete`) and give icon-only actions an `IconButton` label."],
        ["Do not put destructive actions on the primary path without `ButtonVariant.Danger`.",
         "Do not fake loading by changing the label; pass `loading:true`."],
    ),
    "TextInput": (
        ["Use `FormField` when the field needs a required marker, help text, or error relation.",
         "Wire `command`, `change_command`, and `clear_command`; the field is controlled.",
         "Set `invalid` from validation, not by colouring the text."],
        ["Do not edit the model inside `view`; commit through the change command in `update`.",
         "Do not use the secure `PasswordField` path for ordinary text."],
    ),
    "Table": (
        ["Implement `TableSource` with stable `row_key`; the table only builds visible rows.",
         "Use `Dim.Fill()` columns and pin at most the leading identifier column.",
         "Drive sort/filter through the source and `TableProps`; keep selection in the model."],
        ["Do not build all rows eagerly or allocate per offscreen row.",
         "Do not expect trailing pinned columns or multi/range selection in v1."],
    ),
    "VirtualList": (
        ["Implement `ItemSource` with stable keys and a correct `extent`.",
         "Keep `viewport_height`/`offset_y` in the model and update on scroll.",
         "Use it for long homogeneous lists; use `Table` for columns."],
        ["Do not construct offscreen item views yourself.",
         "Do not use variable heights without providing the real extent per index."],
    ),
    "Dialog": (
        ["Open from a model flag and close through `close_command`; keep actions explicit.",
         "Use `ConfirmDialog`/`AlertDialog` for destructive or blocking decisions.",
         "Let the dialog own the focus trap; restore focus by closing it."],
        ["Do not stack dialogs or open one during `view`.",
         "Do not use a dialog for non-blocking status; use `ToastHost`/`Alert`."],
    ),
    "Toast": (
        ["Use `ToastHost` for bounded transient status; cap with `max_visible`.",
         "Give each toast a stable test id and an optional undo action.",
         "Respect reduced motion and keep auto-dismiss data-driven."],
        ["Do not use toasts for errors that require a decision; use a dialog or `ErrorState`.",
         "Do not create an unbounded toast list."],
    ),
    "Tabs": (
        ["Keep `selected` in the model and give each `TabItem` a command.",
         "Use tabs for peer views in one context, not for sequential steps.",
         "Keep labels short and stable; badges carry counts."],
        ["Do not nest tab sets or use tabs as a navigation sidebar.",
         "Do not hide required content behind an unselected tab."],
    ),
    "Menu": (
        ["Anchor the menu to a real `NodeId` and close through `close_command`.",
         "Group destructive items last and mark them `danger`.",
         "Provide keyboard shortcuts as display text and real commands."],
        ["Do not use a menu for primary navigation.",
         "Do not leave a menu open across unrelated routes."],
    ),
    "Calendar": (
        ["Keep `month`, `selected`, and `today` as model state; use `UiDate` (UTC civil date).",
         "Pass real `min_date`/`max_date` bounds and disable out-of-range days.",
         "Pair with `DatePicker` for a field, or use `Calendar` inline."],
        ["Do not treat the civil date as a timezone-aware timestamp.",
         "Do not compute month grids in app code; the component owns them."],
    ),
    "DatePicker": (
        ["Store the ISO `UiDate` value and month in the model.",
         "Open/close through the supplied commands and keep one picker open at a time.",
         "Validate order/bounds in the model and pass `invalid`."],
        ["Do not parse locale strings in the app; the picker owns the civil date model.",
         "Do not assume a timezone conversion."],
    ),
    "TimePicker": (
        ["Choose 12/24-hour display and a minute step that divides 60.",
         "Use a fixed UTC offset; there is no timezone database.",
         "Validate with `time_is_valid` before committing."],
        ["Do not claim DST or local-timezone behaviour.",
         "Do not pass a minute step that does not divide 60."],
    ),
    "ColorPicker": (
        ["Offer token swatches first; the custom field is for explicit `#RRGGBB`/`rgb()` values.",
         "Validate with the picker's parse result and keep `invalid` in the model.",
         "Use tokens for chrome; custom colours are app data."],
        ["Do not use a raw custom colour where a design token exists.",
         "Do not silently coerce an unparseable value."],
    ),
}

GROUP_GUIDANCE = {
    "kit": (
        ["Compose with tokens (`Space`, `ColorToken`, `Radius`, `TextRole`) and stable keys.",
         "Give interactive or labelled nodes an accessible name and a `test_id` when tests need to find them."],
        ["Do not hard-code colours, pixel spacing, or font sizes in app chrome.",
         "Do not mutate app state or call commands from `view`."],
    ),
    "forms": (
        ["Use `Form`/`FormSection`/`FormField` so labels, hints, errors, and required state stay related.",
         "Keep values controlled and validate in the model; render `invalid`/`error` from it.",
         "Give submit/cancel explicit commands through `FormActions`."],
        ["Do not hand-roll label/description relations for form controls.",
         "Do not submit from `view`; dispatch the command in `update`."],
    ),
    "overlays": (
        ["Anchor overlays to a real node and keep open/selected state in the model.",
         "Close with the supplied command and let the overlay manage focus/keyboard.",
         "Use `CommandPalette` only for searchable command sets."],
        ["Do not render an overlay without an anchor or leave it open on route change.",
         "Do not implement your own focus trap around an overlay."],
    ),
    "dialogs": (
        ["Keep open/closed in model state and close through the command.",
         "Use the danger/alert variants for destructive decisions and provide explicit actions.",
         "Let the dialog own scrim, focus trap, and dismiss semantics."],
        ["Do not stack modal surfaces.",
         "Do not use an overlay for content that should live in the page."],
    ),
    "navigation": (
        ["Keep the active item explicit in the model and use commands for transitions.",
         "Keep labels short; use badges for counts and status for live updates.",
         "Rely on the responsive breakpoints rather than branching on width in app code."],
        ["Do not use navigation components as the only place state lives.",
         "Do not hide the only path to required content on small widths."],
    ),
    "table": (
        ["Virtualize with a real source and stable row keys.",
         "Keep scroll/selection/sort state in the model and update through commands.",
         "Use the table for columns; use `VirtualList` for a single-column feed."],
        ["Do not build every row or allocate per offscreen row.",
         "Do not assume multi/range selection or trailing pinned columns in v1."],
    ),
    "pickers": (
        ["Use the UTC civil date/time types (`UiDate`/`UiTime`) and the supplied commands.",
         "Validate bounds/order/step in the model and pass `invalid`.",
         "Keep one popover open at a time."],
        ["Do not inject locale parsing or timezone conversion.",
         "Do not bypass `min_date`/`max_date`/`minute_step` validation."],
    ),
    "feedback": (
        ["Choose the semantic surface: `Alert` for actionable status, `Callout` for guidance, `EmptyState`/`ErrorState` for whole-panel states.",
         "Use live-region components (`Alert`, `StatusBar`, `StatusDot`) for changing status.",
         "Show determinate progress with a real value; use the indeterminate mode only when unknown."],
        ["Do not use colour alone to convey status; keep a label.",
         "Do not animate repeatedly when reduced motion is on."],
    ),
    "layout": (
        ["Use `Grid`/`Wrap`/`SplitPane` with token gaps and responsive tracks.",
         "Let children use `Dim.Fill()`/`Dim.Fr()` instead of magic widths.",
         "Keep split ratios in the model when the split is controlled."],
        ["Do not nest layouts to fake spacing; use a token gap.",
         "Do not hard-code breakpoints in app code."],
    ),
}

GROUPS = {
    "table": {"VirtualList", "Table", "Tree"},
    "pickers": {"Calendar", "DatePicker", "DateRangePicker", "TimePicker", "ColorPicker"},
    "overlays": {"Menu", "Popover", "Tooltip", "CommandPalette"},
    "dialogs": {"Dialog", "AlertDialog", "ConfirmDialog", "Sheet", "Toast", "ToastHost", "Scrim"},
    "navigation": {"Tabs", "Navbar", "Breadcrumb", "Pagination", "Toolbar", "StatusBar",
                   "Sidebar", "Shell"},
    "feedback": {"Alert", "Callout", "ProgressBar", "Spinner", "EmptyState", "ErrorState",
                 "Stat", "Kbd", "StatusDot"},
    "forms": {"Form", "FormSection", "FormField", "FormActions", "FormErrorSummary",
              "TextInput", "TextArea", "SearchField", "PasswordField", "NumberField"},
    "layout": {"Grid", "Wrap", "SplitPane"},
}


def group_of(c):
    for group, names in GROUPS.items():
        if c["name"] in names:
            return group
    return "kit"


TEST_FILTER = {
    "kit": "kit", "forms": "forms", "overlays": "overlays", "dialogs": "dialogs",
    "navigation": "navigation", "table": "table", "pickers": "pickers",
    "feedback": "feedback", "layout": "kit",
}
# Real gallery fixtures in lang/tests/ui/fixtures. `None` means the group has no
# dedicated per-component golden; the shared kit gallery is cited instead.
FIXTURE = {
    "kit": "kit/gallery_light_1x.png",
    "forms": "forms/forms_light_1x.png",
    "overlays": "kit/gallery_light_1x.png",
    "dialogs": "kit/dialog_light_1x.png",
    "navigation": "kit/nav_1024_light_1x.png",
    "table": "kit/table_light_1x.png",
    "pickers": "pickers/pickers_light_1x.png",
    "feedback": "feedback/feedback_light_1x.png",
    "layout": "kit/gallery_light_1x.png",
}
SPECIAL_FIXTURE = {
    "Tree": "kit/tree_light_1x.png",
    "AlertDialog": "kit/dialog_light_1x.png",
    "ConfirmDialog": "kit/dialog_light_1x.png",
    "Sheet": "kit/sheet_light_1x.png",
}
SOURCE_FILE = {"pickers": "lang/libs/ui_kit/src/pickers.ch"}


def slug(name):
    out = []
    for i, ch in enumerate(name):
        if ch.isupper() and i and not name[i - 1].isupper():
            out.append("-")
        out.append(ch.lower())
    return "".join(out)


def guidance_for(c):
    if c["name"] in GUIDANCE:
        return GUIDANCE[c["name"]]
    return GROUP_GUIDANCE[group_of(c)]


def fixture_for(c):
    if c["name"] in SPECIAL_FIXTURE:
        return SPECIAL_FIXTURE[c["name"]]
    return FIXTURE[group_of(c)]


def props_line(c):
    return ", ".join(f"{n}:{t}" for n, t, req, d, vals in c["props"])


def a11y_line(c):
    a = c["a11y"]
    bits = [f"role={a['role']}"]
    if a["states"]:
        bits.append("states=" + ",".join(a["states"]))
    if a["relations"]:
        bits.append("relations=" + ",".join(a["relations"]))
    if c["required_a11y"]:
        bits.append("required=" + ",".join(c["required_a11y"]))
    return "; ".join(bits)


def test_line(c):
    group = group_of(c)
    fixture = fixture_for(c)
    fixture_path = ROOT / "lang/tests/ui/fixtures" / fixture
    parts = [f"`scripts/ui-test.sh --tcc --filter {TEST_FILTER[group]}`"]
    if fixture and fixture_path.exists():
        parts.append(f"golden `lang/tests/ui/fixtures/{fixture}`")
    return "; ".join(parts)


def llms():
    lines = [
        "# Chemical UI component catalog (generated)",
        "",
        "> Generated from `lang/docs/ui/catalog.json` by `scripts/ui_catalog.py`.",
        "> Regenerate or drift-check with `scripts/ui-catalog.sh` / `--check`.",
        "",
        "Guidance: compose `ui_kit` components with stable keys, typed tokens, and",
        "semantic props. The canonical agent guide is `.agents/skills/ui/SKILL.md`;",
        "per-component pages live in `lang/docs/ui/components/`.",
        "",
    ]
    lines.append("## Example applications")
    lines.append("Full-app references (not catalog components):")
    for name, path, desc in APPS:
        lines.append(f"- {name}: `{path}` — {desc}")
    lines.append("")
    for c in COMPONENTS:
        group = group_of(c)
        do, dont = guidance_for(c)
        lines.append(f"## {c['name']} (ui_kit)")
        lines.append(c["summary"])
        lines.append("Props: " + props_line(c))
        if c["slots"]:
            lines.append("Slots: " + ", ".join(
                f"{s['name']}{'*' if s['required'] else ''}" for s in c["slots"]))
        if c["children"]:
            lines.append("Children: free-form children accepted.")
        if c["defaults"]:
            lines.append("Defaults: " + ", ".join(c["defaults"]))
        lines.append("A11y: " + a11y_line(c))
        if c["keyboard"]:
            lines.append("Keyboard: " + "; ".join(c["keyboard"]))
        lines.append("Usage:")
        for title, code in c["examples"]:
            lines.append(f"- {title}: `{code}`")
        lines.append("Do: " + " ".join(do))
        lines.append("Don't: " + " ".join(dont))
        lines.append(f"Docs: `lang/docs/ui/components/{slug(c['name'])}.md`")
        lines.append(f"Test: {test_line(c)}")
        lines.append("")
    return "\n".join(lines)


def page():
    lines = ["# Component catalog (generated)", "",
             "> Generated from `catalog.json` by `scripts/ui_catalog.py`.",
             "> Per-component pages: [`components/`](components/).", "",
             "## Example applications", ""]
    for name, path, desc in APPS:
        lines.append(f"- [{name}](../../examples/{path.split('/')[-1]}) — {desc}")
    lines.append("")
    for c in COMPONENTS:
        group = group_of(c)
        do, dont = guidance_for(c)
        lines += [f"## {c['name']}", "", c["summary"], "",
                  "| prop | type | required | default |", "|---|---|---|---|"]
        for n, t, req, d, vals in c["props"]:
            enum = f" ({', '.join(vals)})" if vals else ""
            lines.append(f"| `{n}` | `{t}`{enum} | {str(req).lower()} | `{d}` |")
        if c["slots"]:
            lines += ["", "Slots: " + ", ".join(
                f"`{s['name']}`{' (required)' if s['required'] else ''}" for s in c["slots"])]
        if c["children"]:
            lines += ["", "Free-form children accepted."]
        if c["a11y"]:
            lines += ["", "A11y: " + a11y_line(c)]
        lines += ["", "States: " + ", ".join(c["states"]), "",
                  "Do:", ""] + [f"- {x}" for x in do] + ["", "Don't:", ""] + [f"- {x}" for x in dont]
        lines += ["", "Examples:", ""]
        for t, code in c["examples"]:
            lines += [f"**{t}**", "", "```chemical", code, "```", ""]
        lines += [f"Test: {test_line(c)}", ""]
    return "\n".join(lines)


def component_doc(c):
    group = group_of(c)
    do, dont = guidance_for(c)
    src = SOURCE_FILE.get(group, "lang/libs/ui_kit/src/component.ch")
    lines = [DOC_MARKER, "", f"# {c['name']}", "", c["summary"], "",
             f"- Module: `{c['module']}`",
             f"- Source: `{src}`",
             f"- Catalog entry: `lang/docs/ui/catalog.json` (`{c['name']}`)", ""]
    lines += ["## Props", "", "| prop | type | required | default | values |",
              "|---|---|---|---|---|"]
    for n, t, req, d, vals in c["props"]:
        values = ", ".join(vals) if vals else ""
        lines.append(f"| `{n}` | `{t}` | {str(req).lower()} | `{d}` | {values} |")
    if c["slots"]:
        lines += ["", "## Slots", ""]
        for s in c["slots"]:
            lines.append(f"- `{s['name']}` — {s['description']}"
                         + (" (required)" if s["required"] else ""))
    if c["children"]:
        lines += ["", "## Children", "", "Accepts free-form children (see the example)."]
    lines += ["", "## Minimal usage", ""]
    for title, code in c["examples"]:
        lines += [f"**{title}**", "", "```chemical", code, "```", ""]
    a = c["a11y"]
    lines += ["## Semantics / accessibility", "",
              f"- Role: `{a['role']}`",
              f"- Required a11y: {', '.join(c['required_a11y']) if c['required_a11y'] else 'none'}",
              f"- States: {', '.join(a['states']) if a['states'] else 'none'}",
              f"- Relations: {', '.join(a['relations']) if a['relations'] else 'none'}"]
    if c["keyboard"]:
        lines += ["", "Keyboard:", ""] + [f"- {k}" for k in c["keyboard"]]
    lines += ["", "## Do", ""] + [f"- {x}" for x in do]
    lines += ["", "## Don't", ""] + [f"- {x}" for x in dont]
    lines += ["", "## Test / golden reference", "",
              f"- Component test group: {test_line(c)}",
              "- Catalog metadata/examples: `scripts/ui-test.sh --tcc --filter kit` (all 73 components)",
              ""]
    return "\n".join(lines)


def docs():
    out = {DOCS / "README.md": docs_index()}
    for c in COMPONENTS:
        out[DOCS / f"{slug(c['name'])}.md"] = component_doc(c)
    return out


def docs_index():
    lines = [DOC_MARKER, "", "# UI component pages", "",
             "Generated from `lang/docs/ui/catalog.json`; one page per catalog",
             "component. Use this index with `llms.txt` and",
             "`.agents/skills/ui/SKILL.md`.", ""]
    current = None
    for c in COMPONENTS:
        group = group_of(c)
        if group != current:
            labels = {"kit": "Primitives & controls", "forms": "Forms & inputs",
                      "overlays": "Overlays", "dialogs": "Dialogs, sheets & toasts",
                      "navigation": "Navigation", "table": "Data views",
                      "pickers": "Pickers", "feedback": "Feedback & status",
                      "layout": "Layout"}
            lines += ["", f"## {labels.get(group, group.title())}", ""]
            current = group
        lines.append(f"- [{c['name']}]({slug(c['name'])}.md) — {c['summary']}")
    lines.append("")
    return "\n".join(lines)


def outputs():
    return {OUT_CODE: gen_code(), CATALOG: json_catalog(), LLMS: llms(), PAGE: page()}


def main():
    check = "--check" in sys.argv[1:]
    files = outputs()
    files.update(docs())
    bad = []
    if check:
        for path, text in files.items():
            if not path.exists() or path.read_text(encoding="utf-8") != text:
                bad.append(str(path))
        # A generated page that no longer corresponds to a catalog component is
        # drift too. Only files carrying our marker are considered.
        if DOCS.exists():
            for path in DOCS.glob("*.md"):
                if path in files:
                    continue
                try:
                    head = path.read_text(encoding="utf-8")[:len(DOC_MARKER)]
                except OSError:
                    continue
                if head == DOC_MARKER:
                    bad.append(str(path))
        if bad:
            print("ui-catalog: stale: " + ", ".join(sorted(bad)))
            return 1
    else:
        for path, text in files.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8")
        if DOCS.exists():
            for path in DOCS.glob("*.md"):
                if path in files:
                    continue
                try:
                    head = path.read_text(encoding="utf-8")[:len(DOC_MARKER)]
                except OSError:
                    continue
                if head == DOC_MARKER:
                    path.unlink()
    print(f"ui-catalog: {len(COMPONENTS)} components, {len(files)} files, "
          + ("OK" if check else "wrote catalog/docs"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
