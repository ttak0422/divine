# Offline dependency graph

The provisional `lib.mkGraph { pkgs; configuration; }` API builds a single HTML
file with an interactive graph and inline documentation. It uses the compiler's
input normalization and dependency resolution, so unknown fields and conflicting
repeated definitions still fail rather than producing a partial graph. The
export does not generate or validate the runtime plan, read Lua callback files,
or execute inline check functions. It still evaluates the package identities and
other inputs needed for the dependency graph.

## Export from a flake

For example, add a graph package to your configuration flake:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    divine.url = "github:ttak0422/divine";
  };

  outputs = { nixpkgs, divine, ... }:
    let
      system = "aarch64-darwin"; # Use your target system.
      pkgs = nixpkgs.legacyPackages.${system};
      configuration = {
        plugins = [
          {
            plugin = pkgs.vimPlugins.telescope-nvim;
            lazy = true;
            onCommands = "Telescope";
            doc = "Search files and buffers. Requires plenary.";
            dependPlugins = [
              {
                plugin = pkgs.vimPlugins.plenary-nvim;
                doc = "Lua helpers used by Telescope.";
              }
            ];
            config = # lua
              ''
                require("telescope").setup({})
              '';
          }
        ];
      };
    in {
      packages.${system}.graph = divine.lib.mkGraph {
        inherit pkgs configuration;
      };
    };
}
```

Use a divine revision containing this provisional API. You can reuse the same
`configuration` value passed to `mkBundle` and `mkDocs`.

```sh
nix build .#graph
open result # macOS
```

On other systems, open the `result` file in a browser. The file includes its SVG,
styles, script and data; it works offline without a web server, CDN or runtime
Graphviz installation. Graphviz and the nixpkgs Markdown parser (markdown-it-py)
are build dependencies only. Building can still need network access for Nix inputs
and build dependencies.

## Read the graph

**Overview** shows the node, load unit and root counts. The list follows the
resolver's prerequisite-first order. Nodes in the same cycle share a number.
This order describes the dependency plan. Deferred units run only on demand.

- Package nodes identify physical plugin output paths. Two packages with the
  same display name remain separate nodes when their output paths differ. The
  inspector includes their identities in links to distinguish them.
- Solid arrows point from a configuration to its prerequisite. These are
  explicit `dependPlugins` edges, not Nix derivation build dependencies or
  implicit package `dependencies` metadata.
- Package-group configuration nodes represent individual `packages = [ ... ];`
  occurrences. Dashed numbered links show ordered membership, not dependency
  edges. Overlapping groups keep independent documentation and configuration.
- Cycle boundaries show strongly connected components (SCCs), including
  self-dependencies. Each SCC is one load unit; its ownership is separate from
  membership in a package group.
- Roots are entries in the composed configuration. Declaration locations such
  as `plugins[0]` are input positions, not original file names or line numbers.
- **Startup** and **Deferred** describe the resolved load unit. A package's own
  unit can be deferred while the physical package is needed at startup by a
  group. Check **Startup demand** in the inspector for both values.
- Global, plugin and package-group `extraPackages` appear in separate inspector
  lists as text, not nodes or edges. The graph reads `pname` (or `name`) without
  using the tool's output path. Identical labels collapse even when they represent
  distinct runtime packages; runtime tool resolution continues to use output paths.
  Custom names must be evaluable without the output path for this to avoid it.

## Explore a configuration

Hover over a node or focus it with Tab to preview its documentation and
highlight its links. Click, press Enter or Space, or choose an entry from the
load unit list to pin the details. Follow **Prerequisites** and **Required by**
to move in either direction. **Group members** and **Member of** navigate
ordered membership separately. Expand **Identity and declarations** for the
full node ID, load unit ID and input positions. **Overview** or Escape returns
to the list.

Press `/` to focus search. Type part of a name, identity or documentation to
dim unrelated nodes. Press Enter repeatedly to visit the matches. The theme
button switches between light and dark for this page. The initial theme follows
the browser preference.

The diagram opens centered and fits the available space as the window changes.
At small scales the viewer gives labels the full node width. When a fitted
graph is below 50%, following a search result or inspector link restores 100%
to make the target readable. A manual zoom level stays fixed until you choose
**Fit**. Click the percentage between the zoom buttons to return to 100%.

Scroll to pan. Hold Ctrl while turning the mouse wheel, or pinch on a trackpad,
to zoom around the pointer within the scrollable bounds. Pixel, line and page
wheel deltas are normalized. Safari's gesture events are supported alongside
the Ctrl-wheel pinch events used by other browsers. Gestures outside the
diagram retain the browser's normal behavior.

## Documentation and privacy

Documentation renders CommonMark headings, paragraphs, nested lists, emphasis,
blockquotes, inline and fenced code, and links. Parsing happens during the Nix
build; the browser creates only allowed DOM elements and never inserts doc HTML.
Raw HTML stays literal, and images show their alternative text without loading
resources, including embedded images. Only absolute HTTP, HTTPS and mailto links
are active; they open on explicit activation with no opener or referrer. Relative,
protocol-relative and unsafe URL schemes stay inert. Labels remain plain text.
Missing and empty inline documentation are valid. Equal strings in repeated
singleton declarations merge and conflicting strings fail.

This is a configuration loading graph, not a Nix build graph or a recording of
runtime load events. Lua callback source, check functions and arbitrary package
metadata are excluded. The HTML does include inline docs, output-path identities
and declaration locations: review it for private information before sharing it.

Public API names and group semantics remain provisional. This viewer does not
change the review status of the [resolution policies](resolution.md) or
[architecture decisions](adr/README.md).

## Browser layout check

The Nix checks include generated HTML and dependency-free viewer contract tests.
For an additional real-browser regression check, with Playwright's Python package
and Chromium already installed, run:

```sh
nix build .#graph
python3 tests/graph-browser.py result
```

This checks the actual export for centered placement, label bounds, navigation,
theme switching and narrow-screen layout. A synthetic tall SVG exercises Fit,
ordinary wheel scrolling, pointer-anchored Ctrl-wheel zoom, synthetic Safari
gestures and inspector scrolling. The fixture HTML from the graph check also
exercises Markdown and hostile docs.
Browser automation does not verify physical trackpad gesture delivery or replace
manual testing on each browser and operating system. It does not add a browser
dependency to the normal development shell or runtime bundle.
