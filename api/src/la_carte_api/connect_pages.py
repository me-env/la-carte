"""The /connect pages' data (specs 033e, 033f): one row per app, in the home grid's order.

Texts are spec 033d's "Source of truth" table plus 033e's per-page texts and 033f's phone texts,
word for word. In plain
text fields `<url>`, `<claude_add_link>`, `<vscode_link>`, `<vscode_web_link>` and `<cursor_link>`
stand for the deployment's values (`site.py` fills them in, then the template escapes them).
`note`, `phone_note` and `token_steps` are HTML, committed here like the template itself: they
hold only in-site links and `<code>`. The app's Connect an AI App screen (`ConnectApp`) holds the
same commands, diffs and notes: change both, and both tests, together. Never put a token here.
"""

from dataclasses import dataclass
from typing import Literal

Kind = Literal["direct", "paste", "cli", "editor", "pointer"]


@dataclass(frozen=True)
class Logo:
    """The owner's mark, byte for byte (files under `site/media/logos/`, SHA-256 pinned in
    `test_site.py`; T3 Code's is the one derived file: its icon's glyph without the square, spec
    033f decision 10). `dark` only where the owner ships a dark variant. `scale` evens out the
    owners' built-in clear space (design note `docs/design/connect.md`, "Logos"); CSS only."""

    light: str
    dark: str | None
    scale: float


@dataclass(frozen=True)
class ConnectPage:
    slug: str
    name: str
    group: Literal["chat", "coding"]
    caption: str  # the coding tiles' second line
    subtitle: str
    kind: Kind
    next: str  # what to do after the button, <= 60 characters
    logo: Logo
    label: str = ""  # the primary's text (direct, editor, pointer; paste and cli: the template's)
    link: str = ""  # the primary's href (paste: the app link, when the app has one)
    web_link: str = ""  # paste: the https link (the primary, or the browser line under the app's)
    command: str = ""
    diff: str = ""
    diff_note: str = ""
    token_steps: tuple[str, ...] = ()
    token_command: str = ""
    token_diff: str = ""
    token_diff_note: str = ""
    note: str = ""
    # The phone setup of a chat app (spec 033f "Phone texts"); a coding page's phone setup only
    # sends the page to the computer, from the template.
    phone_link: str = ""  # paste: the primary's href on a phone (direct: `link`)
    phone_next: str = ""  # <= 60 characters
    phone_line: str = ""  # paste: the secondary line (direct: the template's browser line)
    phone_note: str = ""


CLAUDE = Logo("Claude-Spark-Clay.svg", None, 0.9)
OPENAI = Logo("OAI_OpenAI-Blossom_Black.svg", "OAI_OpenAI-Blossom_White.svg", 1.65)
MISTRAL = Logo("Mistral-Icon-Gradient-RGB.svg", None, 1)
# OpenCode's file names name the background: `-light` is the dark ink, for a light page.
OPENCODE = Logo("opencode-logo-transparent-light.svg", "opencode-logo-transparent-dark.svg", 0.72)

PASTE_NEXT = "Paste in Terminal and press Return."
ENV_STEPS = (
    "On your computer, add <code>export LA_CARTE_TOKEN=</code> to <code>~/.zshrc</code> and paste"
    " the token after the =.",
    "Open a new terminal and run the command.",
)


CLAUDE_NOTE = (
    "Add it once: it works in Claude on the web, desktop and iPhone, and in Claude Code. The free"
    " plan allows one custom connector. On Team and Enterprise plans, an owner adds it."
)
# "Using another tool?" on the home (spec 033f decision 9): config text, not commands, with `<url>`
# filled in by site.py. The header only in the token variant: an unset variable would send
# `Bearer ` and stop the OAuth sign-in in some clients.
OTHER_CONFIG = """{
  "mcpServers": {
    "la-carte": {
      "url": "<url>"
    }
  }
}"""
OTHER_TOKEN_CONFIG = """{
  "mcpServers": {
    "la-carte": {
      "url": "<url>",
      "headers": {
        "Authorization": "Bearer ${LA_CARTE_TOKEN}"
      }
    }
  }
}"""


def remove_first(cli: str) -> str:
    return f"Added la-carte before? Remove it first: <code>{cli} mcp remove la-carte</code>."


CONNECT_PAGES = (
    ConnectPage(
        slug="claude",
        name="Claude",
        group="chat",
        caption="",
        subtitle="Web, desktop and iPhone",
        kind="direct",
        next="Press Add in Claude, then Connect and sign in.",
        logo=CLAUDE,
        label="Add to Claude",
        link="<claude_add_link>",
        note=CLAUDE_NOTE,
        phone_next="Press Add, then Connect and sign in.",
        phone_note=CLAUDE_NOTE,
    ),
    ConnectPage(
        slug="chatgpt",
        name="ChatGPT",
        group="chat",
        caption="",
        subtitle="Web",
        kind="paste",
        next="Click Add custom MCP server, paste the URL and press Create.",
        logo=OPENAI,
        web_link="https://chatgpt.com/plugins",
        note="ChatGPT adds MCP servers on the web only. On Business and Enterprise plans, an admin"
        " may need to allow it. On Plus and Pro, ChatGPT can't add cards: use"
        ' <a href="/connect/codex#computer">Codex</a>.',
        phone_link="https://chatgpt.com/plugins#no_universal_links",
        phone_next="Tap Add custom MCP server, paste the URL, tap Create.",
        phone_line="ChatGPT adds MCP servers on the web only, so this opens your browser.",
        phone_note="On Business and Enterprise plans, an admin may need to allow it. On Plus and"
        ' Pro, ChatGPT can\'t add cards: use <a href="/connect/claude#phone">Claude</a> or'
        ' <a href="/connect/vibe#phone">Vibe</a>.',
    ),
    ConnectPage(
        slug="vibe",
        name="Vibe",
        group="chat",
        caption="",
        subtitle="Mistral · web, Mac and phone",
        kind="paste",
        next="Paste the URL in New connector › Add custom connector.",
        logo=MISTRAL,
        link="lechat://app/connections",
        web_link="https://chat.mistral.ai/chat/",
        note="Add it once: it works in Vibe on the web, the Mac app and your phone. On a Team"
        " plan, an admin may need to add it.",
        phone_link="https://chat.mistral.ai/connections",
        phone_next="Paste the URL in New connector\u00a0› Add custom connector.",
        phone_line="Opens in your browser. Once added, it works in the Vibe app too.",
        phone_note="On a Team plan, an admin may need to add it.",
    ),
    ConnectPage(
        slug="claude-code",
        name="Claude Code",
        group="coding",
        caption="Terminal",
        subtitle="Anthropic · terminal",
        kind="cli",
        next=PASTE_NEXT,
        logo=CLAUDE,
        command="claude mcp add --transport http --scope user la-carte <url> ;"
        " claude mcp login la-carte",
        diff="""--- ~/.claude.json
+++ ~/.claude.json
@@ "mcpServers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>"
+  }""",
        diff_note="Claude Code adds only this entry to ~/.claude.json, a file it manages. It keeps"
        " your sign-in itself, not in this file.",
        token_steps=(*ENV_STEPS, remove_first("claude")),
        token_command="claude mcp add-json --scope user la-carte"
        """ '{"type":"http","url":"<url>","""
        """"headers":{"Authorization":"Bearer ${LA_CARTE_TOKEN}"}}'""",
        token_diff="""--- ~/.claude.json
+++ ~/.claude.json
@@ "mcpServers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>",
+    "headers": {
+      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
+    }
+  }""",
        token_diff_note="Claude Code adds only this entry to ~/.claude.json. It names"
        " LA_CARTE_TOKEN, never the token.",
        note="Already added the Claude connector and signed in to Claude Code with the same"
        " account? Skip this: Claude Code has it.",
    ),
    ConnectPage(
        slug="codex",
        name="Codex",
        group="coding",
        caption="Terminal",
        subtitle="OpenAI · terminal and IDE",
        kind="cli",
        next=PASTE_NEXT,
        logo=OPENAI,
        command="codex mcp add la-carte --url <url>",
        diff="""--- ~/.codex/config.toml
+++ ~/.codex/config.toml
@@ new table @@
+[mcp_servers.la-carte]
+url = "<url>\"""",
        diff_note="Codex adds only these lines to ~/.codex/config.toml and replaces an older"
        " la-carte entry. It keeps your sign-in itself, not in this file.",
        token_steps=(*ENV_STEPS, remove_first("codex")),
        token_command="codex mcp add la-carte --url <url> --bearer-token-env-var LA_CARTE_TOKEN",
        token_diff="""--- ~/.codex/config.toml
+++ ~/.codex/config.toml
@@ new table @@
+[mcp_servers.la-carte]
+url = "<url>"
+bearer_token_env_var = "LA_CARTE_TOKEN\"""",
        token_diff_note="Codex adds only these lines to ~/.codex/config.toml. They name"
        " LA_CARTE_TOKEN, never the token.",
        note="Works in the Codex CLI, the Codex IDE extension and Codex in the ChatGPT desktop"
        " app. Codex in the cloud doesn't use it.",
    ),
    ConnectPage(
        slug="opencode",
        name="OpenCode",
        group="coding",
        caption="Terminal",
        subtitle="Anomaly · terminal",
        kind="cli",
        next=PASTE_NEXT,
        logo=OPENCODE,
        command="opencode mcp add la-carte --global --url <url> && opencode mcp auth la-carte",
        diff="""--- ~/.config/opencode/opencode.json
+++ ~/.config/opencode/opencode.json
@@ "mcp" › "servers" @@
+  "la-carte": {
+    "type": "remote",
+    "url": "<url>"
+  }""",
        diff_note="OpenCode adds only this entry to ~/.config/opencode/opencode.json"
        " (opencode.jsonc if that is the file you have) and replaces an older la-carte entry."
        " It keeps your comments, and keeps your sign-in itself, not in this file.",
        token_steps=ENV_STEPS,  # no "remove first": `add` replaces the entry
        token_command="opencode mcp add la-carte --global --url <url>"
        " --header 'Authorization=Bearer {env:LA_CARTE_TOKEN}'",
        token_diff="""--- ~/.config/opencode/opencode.json
+++ ~/.config/opencode/opencode.json
@@ "mcp" › "servers" @@
+  "la-carte": {
+    "type": "remote",
+    "url": "<url>",
+    "headers": {
+      "Authorization": "Bearer {env:LA_CARTE_TOKEN}"
+    }
+  }""",
        token_diff_note="OpenCode adds only this entry to ~/.config/opencode/opencode.json. It"
        " names LA_CARTE_TOKEN, never the token.",
        note="For OpenCode 2. On OpenCode 1, leave out --global.",
    ),
    ConnectPage(
        slug="pi",
        name="Pi",
        group="coding",
        caption="Terminal",
        subtitle="pi.dev · terminal",
        kind="cli",
        next=PASTE_NEXT,
        logo=Logo("pi-logo-auto.svg", None, 1.33),
        command='pi mcp add la-carte --url <url> --description "La Carte flashcard deck" ;'
        " pi mcp login la-carte",
        diff="""--- ~/.pi/agent/mcp.json
+++ ~/.pi/agent/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>",
+    "description": "La Carte flashcard deck"
+  }""",
        diff_note="Pi adds only this entry to ~/.pi/agent/mcp.json and replaces an older la-carte"
        " entry. Signing in saves your sign-in in ~/.pi/agent/mcp-auth.json.",
        token_steps=(*ENV_STEPS, remove_first("pi")),
        token_command='pi mcp add la-carte --url <url> --description "La Carte flashcard deck"'
        " --bearer-token-env-var LA_CARTE_TOKEN",
        token_diff="""--- ~/.pi/agent/mcp.json
+++ ~/.pi/agent/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>",
+    "description": "La Carte flashcard deck",
+    "headers": {
+      "Authorization": "Bearer ${LA_CARTE_TOKEN}"
+    }
+  }""",
        token_diff_note="Pi adds only this entry to ~/.pi/agent/mcp.json. It names"
        " LA_CARTE_TOKEN, never the token.",
        note="Needs a recent Pi with built-in MCP. Update Pi if <code>pi mcp</code> isn't found.",
    ),
    ConnectPage(
        slug="vibe-cli",
        name="Vibe CLI",
        group="coding",
        caption="Terminal",
        subtitle="Mistral · terminal",
        kind="cli",
        next=PASTE_NEXT,
        logo=MISTRAL,
        command="vibe mcp add la-carte --url <url>",
        diff="""--- ~/.vibe/config.toml
+++ ~/.vibe/config.toml
@@ end of file @@
+[[mcp_servers]]
+name = "la-carte"
+transport = "streamable-http"
+url = "<url>"
+
+[mcp_servers.auth]
+type = "oauth"
+scopes = []""",
        diff_note="Vibe adds this to ~/.vibe/config.toml and saves the file in its own format, so"
        " comments in it aren't kept. It keeps your sign-in in the Keychain.",
        token_steps=(
            "Copy the token, then run the command on your computer.",
            "Paste the token when it asks and press Return. It isn't shown.",
            remove_first("vibe"),
        ),
        token_command="mkdir -p ~/.vibe && touch ~/.vibe/.env && chmod 600 ~/.vibe/.env &&"
        " printf 'Paste your La Carte token: ' && read -rs t &&"
        " printf 'LA_CARTE_TOKEN=%s\\n' \"$t\" >> ~/.vibe/.env && unset t && echo &&"
        " vibe mcp add la-carte --url <url> --api-key-env LA_CARTE_TOKEN",
        token_diff="""--- ~/.vibe/config.toml
+++ ~/.vibe/config.toml
@@ end of file @@
+[[mcp_servers]]
+name = "la-carte"
+transport = "streamable-http"
+url = "<url>"
+
+[mcp_servers.auth]
+type = "static"
+api_key_env = "LA_CARTE_TOKEN"
--- ~/.vibe/.env
+++ ~/.vibe/.env
@@ end of file @@
+LA_CARTE_TOKEN=<your token>""",
        token_diff_note="Vibe saves config.toml in its own format, so comments in it aren't kept."
        " The token goes in ~/.vibe/.env, which only you can read.",
        note="Mistral's terminal agent; the Vibe Mac app's Code sessions share its settings. For"
        ' Vibe chat, use <a href="/connect/vibe#computer">Vibe</a>.',
    ),
    ConnectPage(
        slug="t3-code",
        name="T3 Code",
        group="coding",
        caption="App",
        subtitle="Runs your coding agents",
        kind="pointer",
        next="Then restart the agent's session in T3 Code.",
        logo=Logo("t3code-mark-black.svg", "t3code-mark-white.svg", 0.9),  # derived (033f)
        label="Set up Claude Code",
        link="/connect/claude-code#computer",
        note="T3 Code runs the agents you already use and loads the MCP servers each one has. Add"
        " La Carte to that agent once.",
    ),
    ConnectPage(
        slug="vscode",
        name="VS Code",
        group="coding",
        caption="Editor",
        subtitle="Microsoft · with GitHub Copilot",
        kind="editor",
        next="Click Install in VS Code, then sign in.",
        logo=Logo("vscode.svg", None, 0.8),
        label="Add to VS Code",
        link="<vscode_web_link>",
        command="open '<vscode_link>'",
        diff="""--- ~/Library/Application Support/Code/User/mcp.json
+++ ~/Library/Application Support/Code/User/mcp.json
@@ "servers" @@
+  "la-carte": {
+    "type": "http",
+    "url": "<url>"
+  }""",
        diff_note="VS Code shows this server and asks before adding it to its mcp.json.",
        note="Needs VS Code with GitHub Copilot's agent mode.",
    ),
    ConnectPage(
        slug="cursor",
        name="Cursor",
        group="coding",
        caption="Editor",
        subtitle="Anysphere",
        kind="editor",
        next="Click Install in Cursor, then sign in.",
        logo=Logo("CUBE_2D_LIGHT.svg", "CUBE_2D_DARK.svg", 0.84),
        label="Add to Cursor",
        link="<cursor_link>",
        command="open '<cursor_link>'",
        diff="""--- ~/.cursor/mcp.json
+++ ~/.cursor/mcp.json
@@ "mcpServers" @@
+  "la-carte": {
+    "url": "<url>"
+  }""",
        diff_note="Cursor shows this server and asks before adding it to ~/.cursor/mcp.json.",
    ),
)
