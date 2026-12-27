// Validate generated artifacts, including the JSON/HTML boundary and SVG IDs.
const assert = require("node:assert/strict");
const fs = require("node:fs");

function read(path) {
  const html = fs.readFileSync(path, "utf8");
  const match = html.match(/<script id="graph-data" type="application\/json">([\s\S]*?)<\/script>/);
  assert.ok(match, "embedded graph data exists");
  assert.equal((html.match(/<script\b/g) || []).length, 2, "only data and viewer scripts exist");
  assert.equal((html.match(/<\/script>/g) || []).length, 2, "docs cannot close script elements");
  assert.ok(!/[<>&]/.test(match[1]), "raw-text data is escaped");
  assert.ok(!/<(?:script|link|img|iframe)\b[^>]*(?:src|href)=/i.test(html), "no external assets");
  assert.ok(html.includes("default-src 'none'"), "restrict network access");
  assert.match(html, /<style>[\s\S]*?\.canvas\s*\{/, "viewer styles are inlined");
  const diagram = html.match(/<div id="graph-viewport"[^>]*>\s*(<svg\b[\s\S]*?<\/svg>)/);
  assert.ok(diagram, "the diagram viewport contains the generated SVG");
  const svg = diagram[1].replace(/&#(x[0-9a-f]+|[0-9]+);/gi, (_, code) =>
    String.fromCodePoint(code[0].toLowerCase() === "x" ? parseInt(code.slice(1), 16) : Number(code)));
  const data = JSON.parse(match[1]);
  assert.equal(data.nodes.length, new Set(data.nodes.map((n) => n.id)).size, "node identities are unique");
  const ids = new Map(data.nodes.map((node) => [node.id, node.svgId]));
  for (const node of data.nodes) {
    assert.equal(svg.split(`id="${node.svgId}"`).length, 2, "each node has exactly one SVG element");
    const targets = node.kind === "configuration" ? node.dependencies.concat(node.members) : node.dependencies;
    for (const target of targets) {
      assert.ok(svg.includes(`class="edge ${node.svgId} ${ids.get(target)}"`), "edge carries both endpoint IDs");
    }
  }
  return { html, data, svg };
}

const { html, data, svg } = read(process.argv[2]);
const decodedSvg = svg
  .replace(/&quot;/g, '"').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
assert.ok(decodedSvg.includes('quotes-"<&>-\\N label'), "DOT labels normalize tab spacing without changing literal punctuation");
assert.equal(data.nodes.length, 6);
assert.deepEqual(data.rootExtraPackageNames, ["graph-fixture-tool"]);
assert.deepEqual(data.nodes.find((n) => n.id.endsWith("-alpha")).extraPackageNames, ["graph-fixture-tool"]);
assert.deepEqual(data.nodes.find((n) => n.id === "packages:plugins[2]").extraPackageNames, ["graph-fixture-tool"]);
assert.equal(data.nodes.filter((n) => n.label === "shared-name").length, 2);
assert.equal(data.nodes.filter((n) => n.cyclic).length, 3);
assert.equal(data.nodes.find((n) => n.label === "undocumented").doc, null);
assert.equal(data.nodes.find((n) => n.id.endsWith("-gamma")).doc, "");
assert.ok(data.nodes.some((n) => n.doc && n.doc.includes("</script><script>globalThis.graphInjected")));
assert.ok(data.nodes.some((n) => n.doc && n.doc.includes("@@GRAPH_SVG@@")));
const documented = data.nodes.find((n) => n.id.endsWith("-alpha"));
assert.ok(documented.docTokens.some((token) => token.type === "heading_open"));
assert.ok(documented.docTokens.some((token) => token.type === "fence"));
assert.ok(documented.docTokens.some((token) => token.type === "bullet_list_open"));
assert.ok(documented.docTokens.some((token) => token.type === "ordered_list_open" && token.attrs.start === 3));
assert.ok(documented.docTokens.some((token) => token.children.some((child) => child.type === "image")));
assert.ok(html.includes("img-src 'none'"));
assert.ok(data.nodes.some((n) => n.doc && n.doc.includes("@@GRAPH_DATA@@ @@GRAPH_SCRIPT@@")));
assert.equal(data.nodes.filter((n) => n.kind === "configuration").length, 2);
assert.deepEqual(read(process.argv[3]).data.nodes, []);
console.log("Generated graph HTML: identity, cycles, groups, escaping and empty graph passed.");
