import Foundation

// The index and the CLI help travel with the app, even without an installed skill.
let agentCapabilities:SheetJSON = [
    "ok":true,"version":appVersion,"format":"json","idField":"id","rowField":"row",
    "commands":[
        "projects":["create","recent","drafts","collect","collections","init","demo","list","get","check","locate"],
        "tasks":["add","insert","update","delete","move","outline","chain","splice","adjust","batch"],
        "schedule":["project","calendar","fields","layout","impact","insights","critical","baseline"],
        "versions":["history","diff","restore"],
        "review":["context","review"],
        "files":["import","merge","export"],
        "cloud":["sync"],"integration":["agent","capabilities"]
    ],
    "examples":[
        "create - --dry-run --summary","locate FILE --row 6","fields FILE","list FILE --critical","insights FILE --task ID",
        "impact FILE - --summary","batch FILE - --if-match REVISION --dry-run",
        "layout FILE --captions title,duration,owner","layout FILE --captions default","history FILE","diff FILE VERSION",
        "sync --status","sync FILE --dry-run","sync FILE --if-match REVISION"
    ],
    "captions":["fields":GanttField.allCases.map(\.rawValue),"default":["title","duration"],"presets":["default","both","none"]],
    "insights":["ready","blocked","verify","overlap","unlocks","latest","compression","chain","wait"],
    "sync":["provider":"feishu","targets":["base","sheets"],"status":"sync FILE --status",
            "preview":"sync FILE --dry-run","publish":"sync FILE --if-match REVISION",
            "reconnect":"sync FILE --reconnect URL --if-match REVISION",
            "requiresAuthorization":true,"usesAppAccount":true,"usesRememberedPeople":true,"resultURL":"url"] as SheetJSON,
    "replay":["agentPrefix":"--agent","agentEnvironment":"APLUS_PROJECT_AGENT=1","scope":"local","unit":"revision"],
    "help":["--help","create --help","sync --help"]
]
