#!/usr/bin/env python3
"""Generate the 'Learn this' Apple Shortcut (.shortcut plist) and sign it.

Usage: python3 build_shortcut.py
The server address and token are NOT baked in: the shortcut reads them at run time from
iCloud Drive > Shortcuts > learn-this.json ({"server": "...", "token": "..."}), which
../set-server.sh writes. Moving the server = editing that one file.
Output: 'Learn this.shortcut' (Share Sheet) and 'Learn clipboard.shortcut' (Back Tap,
Control Center, Action button: sends the clipboard, asks for the word if it is empty).
"""
import plistlib, subprocess, sys, os, uuid

HERE = os.path.dirname(os.path.abspath(__file__))

def text(s):
    """Plain text parameter."""
    return {"Value": {"string": s, "attachmentsByRange": {}}, "WFSerializationType": "WFTextTokenString"}

def var(attachment):
    """A text parameter that is entirely one magic variable."""
    return {"Value": {"string": "￼", "attachmentsByRange": {"{0, 1}": attachment}},
            "WFSerializationType": "WFTextTokenString"}

def text_with(prefix, attachment):
    return {"Value": {"string": prefix + "￼",
                      "attachmentsByRange": {"{%d, 1}" % len(prefix): attachment}},
            "WFSerializationType": "WFTextTokenString"}

SHORTCUT_INPUT = {"Type": "ExtensionInput"}

def dict_param(pairs):
    items = []
    for k, v in pairs:
        items.append({"WFItemType": 0, "WFKey": text(k), "WFValue": v})
    return {"Value": {"WFDictionaryFieldValueItems": items}, "WFSerializationType": "WFDictionaryFieldValue"}

def out(uuid_, name):
    return {"Type": "ActionOutput", "OutputUUID": uuid_, "OutputName": name}

def attach(a):
    """A non-text parameter bound to one variable."""
    return {"Value": a, "WFSerializationType": "WFTextTokenAttachment"}

def wrap(prefix, a, suffix=""):
    return {"Value": {"string": prefix + "\ufffc" + suffix,
                      "attachmentsByRange": {"{%d, 1}" % len(prefix): a}},
            "WFSerializationType": "WFTextTokenString"}

U = {k: str(uuid.uuid4()).upper() for k in ("file", "dict", "server", "token", "device")}
FILE, DICT = out(U["file"], "File"), out(U["dict"], "Dictionary")
SERVER, TOK = out(U["server"], "Dictionary Value"), out(U["token"], "Dictionary Value")
DEVICE_OUT = out(U["device"], "Device Details")

def get_value(key, u):
    return {"WFWorkflowActionIdentifier": "is.workflow.actions.getvalueforkey",
            "WFWorkflowActionParameters": {"UUID": u, "WFInput": attach(DICT),
                                           "WFGetDictionaryValueType": "Value", "WFDictionaryKey": key}}

def make_actions(word, before=()):
    return list(before) + [
      # Shared config from iCloud Drive/Shortcuts/learn-this.json
      {"WFWorkflowActionIdentifier": "is.workflow.actions.documentpicker.open",
       "WFWorkflowActionParameters": {"UUID": U["file"], "WFGetFilePath": "learn-this.json",
                                      "WFShowFilePicker": False, "WFFileErrorIfNotFound": True}},
      {"WFWorkflowActionIdentifier": "is.workflow.actions.detect.dictionary",
       "WFWorkflowActionParameters": {"UUID": U["dict"], "WFInput": attach(FILE)}},
      get_value("server", U["server"]),
      get_value("token", U["token"]),
      # Device model (iPad / Mac / iPhone) -> "device" field
      {"WFWorkflowActionIdentifier": "is.workflow.actions.getdevicedetails",
       "WFWorkflowActionParameters": {"UUID": U["device"], "WFDeviceDetail": "Device Model"}},
      # POST to <server>/ingest
      {"WFWorkflowActionIdentifier": "is.workflow.actions.downloadurl",
       "WFWorkflowActionParameters": {
           "WFURL": wrap("", SERVER, "/ingest"),
           "WFHTTPMethod": "POST",
           "WFHTTPBodyType": "JSON",
           "ShowHeaders": True,
           "WFHTTPHeaders": dict_param([("Authorization", wrap("Bearer ", TOK))]),
           "WFJSONValues": dict_param([
               ("text", var(word)),
               ("device", var(DEVICE_OUT)),
               ("source_app", text("shortcut")),
           ]),
       }},
      {"WFWorkflowActionIdentifier": "is.workflow.actions.notification",
       "WFWorkflowActionParameters": {
           "WFNotificationActionTitle": "Saved for learning",
           "WFNotificationActionBody": var(word),
           "WFNotificationActionSound": False}},
  ]

# --- "Learn clipboard": for Back Tap / Control Center / Action button. Takes the clipboard;
# if it is empty, asks for the word. ---
CU = {k: str(uuid.uuid4()).upper() for k in ("clip", "ask", "group")}
CLIP, ASKED = out(CU["clip"], "Clipboard"), out(CU["ask"], "Provided Input")
WORD = {"Type": "Variable", "VariableName": "Word"}

def cond(mode, extra=None):
    p = {"GroupingIdentifier": CU["group"], "WFControlFlowMode": mode}
    p.update(extra or {})
    return {"WFWorkflowActionIdentifier": "is.workflow.actions.conditional", "WFWorkflowActionParameters": p}

def set_word(a):
    return {"WFWorkflowActionIdentifier": "is.workflow.actions.setvariable",
            "WFWorkflowActionParameters": {"WFVariableName": "Word", "WFInput": attach(a)}}

clipboard_prelude = [
    {"WFWorkflowActionIdentifier": "is.workflow.actions.getclipboard",
     "WFWorkflowActionParameters": {"UUID": CU["clip"]}},
    cond(0, {"WFCondition": 100, "WFInput": {"Type": "Variable", "Variable": attach(CLIP)}}),  # has any value
    set_word(CLIP),
    cond(1),
    {"WFWorkflowActionIdentifier": "is.workflow.actions.ask",
     "WFWorkflowActionParameters": {"UUID": CU["ask"], "WFInputType": "Text",
                                    "WFAskActionPrompt": "Word or phrase to learn"}},
    set_word(ASKED),
    cond(2),
]

def base(actions):
    return {
        "WFWorkflowClientVersion": "2607.0.3",
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowIcon": {"WFWorkflowIconStartColor": 4282601983, "WFWorkflowIconGlyphNumber": 59511},
        "WFWorkflowImportQuestions": [],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowActions": actions,
    }

share = base(make_actions(SHORTCUT_INPUT))
share.update({
    "WFWorkflowTypes": ["ActionExtension", "QuickActions"],
    "WFQuickActionSurfaces": ["ServicesMenu", "Finder"],
    "WFWorkflowInputContentItemClasses": ["WFStringContentItem", "WFRichTextContentItem", "WFURLContentItem"],
    "WFWorkflowHasShortcutInputVariables": True,
    "WFWorkflowNoInputBehavior": {"Name": "WFWorkflowNoInputBehaviorGetClipboard"},
})

clip = base(make_actions(WORD, clipboard_prelude))
clip.update({"WFWorkflowTypes": [], "WFWorkflowInputContentItemClasses": [],
             "WFWorkflowHasShortcutInputVariables": False})

def build(shortcut, unsigned_name, signed_name):
    out_path = os.path.join(HERE, unsigned_name)
    with open(out_path, "wb") as f:
        plistlib.dump(shortcut, f)
    print("wrote", out_path)
    signed = os.path.join(HERE, signed_name)
    r = subprocess.run(["shortcuts", "sign", "--mode", "anyone", "--input", out_path, "--output", signed],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print("sign failed:", r.stdout, r.stderr)
        sys.exit(1)
    print("signed ->", signed)

build(share, "LearnThis.shortcut", "Learn this.shortcut")
build(clip, "LearnClipboard.shortcut", "Learn clipboard.shortcut")
