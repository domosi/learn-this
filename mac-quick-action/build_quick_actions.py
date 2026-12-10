#!/usr/bin/env python3
"""Build (and optionally install) two Automator Quick Actions for macOS.

  "Learn this"              takes the selected text  -> right-click > Services, in native apps
  "Learn this (clipboard)"  takes no input, reads the clipboard -> works from ANY app via a
                            global keyboard shortcut (copy first, then press the hotkey)

Usage:
  python3 build_quick_actions.py [--install] [API_URL] [TOKEN]
Both are only fallbacks: the shared config in iCloud Drive wins when it exists (see set-server.sh).
"""
import os, plistlib, shutil, sys, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
args = [a for a in sys.argv[1:] if not a.startswith("--")]
INSTALL = "--install" in sys.argv

API_URL = args[0] if len(args) > 0 else "https://PROJECT.web.app/ingest"
TOKEN = args[1] if len(args) > 1 else ""

SCRIPT = r'''export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin
API_URL=%(url)r
TOKEN=%(token)r
# Shared config (iCloud Drive > Shortcuts > learn-this.json) wins, so the server can move without reinstalling.
CFG="$HOME/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/learn-this.json"
if [ -f "$CFG" ]; then
  eval "$(python3 -c 'import json,sys,shlex
c = json.load(open(sys.argv[1]))
if c.get("server"): print("API_URL=" + shlex.quote(c["server"].rstrip("/") + "/ingest"))
if c.get("token"): print("TOKEN=" + shlex.quote(c["token"]))' "$CFG" 2>/dev/null)"
fi
TEXT="$(%(read_cmd)s | head -c 16384)"
if [ -z "${TEXT//[[:space:]]/}" ]; then
  osascript -e 'display notification "Nothing selected / clipboard empty" with title "Learn this"'
  exit 0
fi
APP="$(osascript -e 'tell application "System Events" to get name of first application process whose frontmost is true' 2>/dev/null)"
BODY="$(TEXT="$TEXT" APP="$APP" SRC=%(src)r python3 -c 'import json,os,datetime; print(json.dumps({"text": os.environ["TEXT"].strip(), "source_app": os.environ.get("APP") or os.environ["SRC"], "device": "mac", "captured_at": datetime.datetime.utcnow().isoformat()+"Z", "lang": "en"}))')"
MSG="${TEXT:0:80}"; MSG="${MSG//\"/}"; MSG="${MSG//\\/}"
if curl -fsS -m 10 -X POST "$API_URL" -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "$BODY" >/dev/null 2>&1; then
  osascript -e "display notification \"$MSG\" with title \"Saved for learning\""
else
  osascript -e "display notification \"Could not reach $API_URL\" with title \"Learn this failed\""
  exit 0
fi
'''

def workflow_doc(command, takes_input):
    itype = "com.apple.Automator.text" if takes_input else "com.apple.Automator.nothing"
    return {
        "AMApplicationBuild": "534",
        "AMApplicationVersion": "2.10",
        "AMDocumentVersion": "2",
        "connectors": {},
        "workflowMetaData": {
            "applicationBundleIDsByPath": {},
            "applicationPaths": [],
            "inputTypeIdentifier": itype,
            "outputTypeIdentifier": "com.apple.Automator.nothing",
            "presentationMode": 11,
            "processesInput": False,
            "serviceInputTypeIdentifier": itype,
            "serviceOutputTypeIdentifier": "com.apple.Automator.nothing",
            "serviceProcessesInput": False,
            "systemImageName": "NSActionTemplate",
            "useAutomaticInputType": False,
            "workflowTypeIdentifier": "com.apple.Automator.servicesMenu",
        },
        "actions": [{
            "isViewVisible": 1,
            "action": {
                "AMAccepts": {"Container": "List", "Optional": True, "Types": ["com.apple.cocoa.string"]},
                "AMActionVersion": "2.0.3",
                "AMApplication": ["Automator"],
                "AMParameterProperties": {"COMMAND_STRING": {}, "CheckedForUserDefaultShell": {}, "inputMethod": {}, "shell": {}, "source": {}},
                "AMProvides": {"Container": "List", "Types": ["com.apple.cocoa.string"]},
                "ActionBundlePath": "/System/Library/Automator/Run Shell Script.action",
                "ActionName": "Run Shell Script",
                "ActionParameters": {
                    "COMMAND_STRING": command,
                    "CheckedForUserDefaultShell": True,
                    "inputMethod": 0,   # 0 = pass input to stdin
                    "shell": "/bin/zsh",
                    "source": "",
                },
                "BundleIdentifier": "com.apple.RunShellScript",
                "CFBundleVersion": "2.0.3",
                "CanShowSelectedItemsWhenRun": False,
                "CanShowWhenRun": True,
                "Category": ["AMCategoryUtilities"],
                "Class Name": "RunShellScriptAction",
                "InputUUID": str(uuid.uuid4()).upper(),
                "Keywords": ["Shell", "Script", "Command", "Run", "Unix"],
                "OutputUUID": str(uuid.uuid4()).upper(),
                "UUID": str(uuid.uuid4()).upper(),
                "UnlocalizedApplications": ["Automator"],
                "arguments": {
                    "0": {"default value": 0, "name": "inputMethod", "required": "0", "type": "0", "uuid": "0"},
                    "1": {"default value": False, "name": "CheckedForUserDefaultShell", "required": "0", "type": "0", "uuid": "1"},
                    "2": {"default value": "", "name": "source", "required": "0", "type": "0", "uuid": "2"},
                    "3": {"default value": "", "name": "COMMAND_STRING", "required": "0", "type": "0", "uuid": "3"},
                    "4": {"default value": "/bin/sh", "name": "shell", "required": "0", "type": "0", "uuid": "4"},
                },
                "conversionLabel": 0,
                "isViewVisible": 1,
                "location": "309.000000:305.000000",
                "nibPath": "/System/Library/Automator/Run Shell Script.action/Contents/Resources/Base.lproj/main.nib",
            },
        }],
    }

def info_plist(menu_title, takes_input):
    svc = {
        "NSBackgroundColorName": "background",
        "NSIconName": "NSActionTemplate",
        "NSMenuItem": {"default": menu_title},
        "NSMessage": "runWorkflowAsService",
    }
    if takes_input:
        svc["NSSendTypes"] = ["public.utf8-plain-text"]
    return {"NSServices": [svc]}

def build(name, takes_input, read_cmd, src):
    out = os.path.join(HERE, "build", name + ".workflow")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(os.path.join(out, "Contents"))
    cmd = SCRIPT % {"url": API_URL, "token": TOKEN, "read_cmd": read_cmd, "src": src}
    with open(os.path.join(out, "Contents", "document.wflow"), "wb") as f:
        plistlib.dump(workflow_doc(cmd, takes_input), f)
    with open(os.path.join(out, "Contents", "Info.plist"), "wb") as f:
        plistlib.dump(info_plist(name, takes_input), f)
    print("built", out)
    if INSTALL:
        dest = os.path.expanduser("~/Library/Services/" + name + ".workflow")
        shutil.rmtree(dest, ignore_errors=True)
        shutil.copytree(out, dest)
        print("installed", dest)
    return out

build("Learn this", True, "cat", "mac")
build("Learn this (clipboard)", False, "pbpaste", "mac-clipboard")
if INSTALL:
    os.system("/System/Library/CoreServices/pbs -update >/dev/null 2>&1; /System/Library/CoreServices/pbs -flush >/dev/null 2>&1")
    print("services registry refreshed")
