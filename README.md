# @vl4dt/godot-skills

**Godot game development skills for AI coding agents.**

A complete, distributable, open-source skill package providing domain knowledge, best practices, and patterns for Godot 4.x game development with full Godot 4.8 feature coverage. Compatible with pi-agent and 30+ other coding agents via the [Agent Skills Open Standard](https://agentskills.io).

## Quick Start

### Install in pi-agent
```bash
pi install npm:@vl4dt/godot-skills
```

### Install from GitHub
```bash
pi install git:github.com/vl4dt/godot-skills@v0.1.0
```

### Local development
```bash
cd /path/to/your-project
pi install ./path/to/godot-skills -l
```

## Available Skills

| Skill | Description |
|-------|-------------|
| **godot-project-setup** | Scaffold a new Godot 4.x project: folder structure, project settings of a new 4.8 project, version control files, export presets, GDScript or C# |
| **godot-brainstorming** | Architecture decisions per genre, scene organization, choosing renderer, physics engine and network model |
| **godot-architecture** | Composition, autoloads, dependency injection, loading scenes and scaling a project |
| **godot-gdscript-patterns** | GDScript best practices: node composition, typed signals, scene instantiation, resources, singletons, event buses |
| **godot-csharp-patterns** | C# patterns: .NET 10 setup, exports, signals, async, performance, interop with GDScript and GDExtension |
| **godot-state-management** | Enum states, state machines, hierarchical states and behavior trees |
| **godot-code-review** | Common pitfalls, performance checklist, code style, memory management, warnings worth turning on |
| **godot-debugging** | Debugging workflow, common errors and their fixes, profiling, network debugging, export troubleshooting |
| **godot-headless-workflow** | Development loop without the editor for agents and CI: checks that catch what exit codes hide, gdUnit4, safe scene editing, Android/iOS export, RevenueCat |
| **godot-47-migration** | Upgrading to 4.7: breaking changes, changed defaults, new features |
| **godot-48-migration** | Upgrading to 4.8: breaking changes, .NET 10, the Android build layout, new features |
| **godot-physics** | Collision layers/masks, rigid bodies, character controllers, areas, interpolation, queries without garbage (4.8) |
| **godot-animation** | AnimationPlayer and AnimationTree, state machines, blend spaces, observers (4.8), root motion, tweens |
| **godot-jolt-physics** | Jolt in Godot 4.6+ (tested on 4.8), focused on soft bodies: cushions and cloth, reliable collisions, soft against soft, IK hands that press, grip and lift, settings and joints, silent-failure checks |
| **godot-soft-body-cloth** | Soft body collisions and live cloth with the PPF Cloth plugin 0.2 (tested on 4.8): flesh that dents, two characters that grapple, clothes, cost and limits |
| **godot-inverse-kinematics** | IK for any rig in 3D and 2D, Godot 4.6+ (tested on 4.8): solver choice, foot placement, reaching, aiming, legged creatures, tails, two-character contact (hug, sparring, dancing, carrying, wrestling), hair and clothing that stay clear, silent-failure checks |
| **godot-input** | Input map, polling and events, gamepads with touchpad and gyro, remapping, touch and VirtualJoystick |
| **godot-ui** | Containers, themes and theme sounds (4.8), focus and gamepad navigation, text that fits, drag and drop, accessibility |
| **godot-audio** | Players and buses, spatial audio, randomization, dynamic music, menu sounds (4.8), subtitles |
| **godot-shaders-vfx** | Shaders, particles, trails, decals, screen effects and compositor effects |
| **godot-i18n** | CSV and gettext translations, plurals, right-to-left text, fonts, language choice |
| **godot-dialog-systems** | Dialogue data, branching, typewriter effect, voice and portraits |
| **godot-inventory-economy** | Items as resources, stacks, equipment, drag and drop, fuzzy search (4.8), shops |
| **godot-save-systems** | Safe files, versions and migration, corruption recovery, cloud saves |
| **godot-performance** | Measuring, draw calls, LOD, MultiMesh, pooling, threads, texture streaming (4.8), mobile |
| **godot-networking** | RPCs, server authority, spawner and synchronizer, prediction, lag compensation, dedicated servers, Steam add-ons |

## Godot 4.8 Feature Coverage

The skills target Godot 4.8 and mark what needs a newer version than 4.0. New in 4.8 and covered:

- GUI sounds in themes, text that shrinks to fit, better gamepad navigation in menus
- AnimationTree observers, Makima interpolation, scaling single bones
- Physics queries without garbage, joint target rotations with Jolt
- Texture streaming, contact shadows and the new shadow settings
- Gamepad touchpads, self-calibrating gyro, long press
- Preferred languages, plural forms in spin boxes, `FuzzySearch`
- C# on .NET 10, the new Android build layout and SDK setup
- New GDScript warnings

Every GDScript, shader and C# sample is compiled against Godot 4.8 in CI, and every example project runs:

```bash
./scripts/check-godot.sh /path/to/godot   # GDScript, shaders, examples
./scripts/check-csharp.sh                 # C#, needs the .NET 10 SDK
```

## MCP Bridge (Phase 2 — Optional)

The MCP bridge provides live Godot editor integration via the Model Context Protocol. When enabled, skills can query the running editor for scene trees, run scenes, inspect debugger output, and modify project settings in real time.

### Architecture

```
AI Agent (pi/Claude/Cursor/etc.)
    │
    ▼
MCP Client (built into agent or via adapter)
    │
    ▼  stdio transport
Godot MCP Server (Node.js, 25 tools)
    │
    ▼  WebSocket JSON-RPC 2.0
Godot Editor (4.7+) with MCP plugin
```

### Tool Categories (25 total)

| Category | Tools | Purpose |
|----------|-------|---------|
| **Scene** | 7 | Tree inspection, node creation/removal, property editing |
| **Script** | 4 | Script create/edit/read/validate with tween_await() detection |
| **Project** | 3 | Settings read/write, class database queries |
| **Runtime** | 5 | Run/stop/pause scenes, debugger output, log reading |
| **File** | 5 | Browse/read/write/search/delete project files |
| **Visualization** | 1 | Generate project structure graphs |

### Setup

#### 1. Build the MCP server

```bash
cd mcp-bridge/godot-mcp-server
npm install
npm run build
```

#### 2. Configure your agent

**pi-agent**: Create `~/.pi/mcp-config/global.mcp.json`:
```json
{
  "mcpServers": {
    "godot": {
      "command": "node",
      "args": ["<path-to-godot-skills>/mcp-bridge/godot-mcp-server/dist/index.js"]
    }
  }
}
```

**Claude Code**: Create `.mcp.json` in your project root (see `mcp-bridge/pi-mcp-config/claude-code.mcp.json`).

**Cursor / Windsurf**: Add the MCP config to your project-level settings (see `mcp-bridge/pi-mcp-config/.mcp.json`).

#### 3. Start Godot editor with MCP plugin

The Godot editor must be running with the MCP bridge plugin enabled on `ws://127.0.0.1:6789`.

### Graceful Degradation

Phase 1 skills work independently of the MCP bridge. If the editor is not running:
- Skills fall back to static knowledge without live editor access
- MCP tool calls return error code `-32000` (Godot editor not responding)
- Agents handle this gracefully and continue with available knowledge

For full details, see [mcp-bridge/README.md](mcp-bridge/README.md) and [mcp-bridge/protocol.md](mcp-bridge/protocol.md).

## Cross-Agent Compatibility

This package is compatible with:

| Agent | Status |
|-------|--------|
| pi-agent | Full support |
| Claude Code | Via `.claude/skills/` |
| Codex CLI (OpenAI) | Via `.codex/skills/` |
| Gemini CLI | Partial support |
| Cursor | Partial support |
| Cline | Via `.cline/skills/` |
| Kiro | Emerging support |

Each skill follows the [Agent Skills Open Standard](https://agentskills.io/specification) with proper SKILL.md frontmatter (name, description), progressive disclosure, and agent-specific extensions in `agents/` subdirectories.

## Installation for Other Agents

### Claude Code
```bash
# Copy skills to Claude Code's skills directory
cp -r /path/to/godot-skills/skills ~/.claude/skills/
```

### Codex CLI (OpenAI)
```bash
# Copy skills to Codex CLI's skills directory
cp -r /path/to/godot-skills/skills ~/.codex/skills/
```

### Cline
```bash
# Copy skills to Cline's skills directory
cp -r /path/to/godot-skills/skills ~/.cline/skills/
```

## Package Structure

```
godot-skills/
├── package.json           # npm package with pi manifest
├── README.md              # This file
├── AGENTS.md              # Cross-agent usage guide
├── LICENSE                # MIT License
├── docs/
│   ├── architecture.md    # Design decisions and ADRs
│   └── contributing.md    # Contributor guide
├── skills/                # One folder per skill
│   └── godot-<name>/
│       ├── SKILL.md
│       ├── agents/        # Settings for single agents
│       ├── references/    # Details, loaded when needed (some skills)
│       ├── assets/        # Scripts to copy into a game (some skills)
│       └── scripts/       # Tools (some skills)
├── scripts/
│   ├── new-godot-project.sh   # New Godot 4.8 project
│   ├── validate-gdscript.gd   # Compiles all scripts of a Godot project
│   ├── check-godot.sh         # Compiles the samples, runs the examples
│   └── check-csharp.sh        # Compiles the C# samples
├── mcp-bridge/            # Phase 2: Optional MCP server
│   ├── README.md
│   ├── godot-mcp-server/
│   └── pi-mcp-config/
└── examples/              # Reference projects
    ├── minimal-rpg/
    ├── platformer-2d/
    └── multiplayer-lobby/
```

## License

MIT License. See [LICENSE](LICENSE) for details.

## Contributing

See [docs/contributing.md](docs/contributing.md) for contribution guidelines.

---

Built for the [Agent Skills Open Standard](https://agentskills.io) ecosystem.
