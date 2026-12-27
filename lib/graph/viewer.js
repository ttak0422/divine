/* Standalone viewer. Treat labels, IDs, tool names and documentation as text. */
(() => {
  "use strict";
  const get = (id) => document.getElementById(id);
  const setText = (id, value) => { get(id).textContent = value; };
  const viewport = get("graph-viewport");
  const data = JSON.parse(get("graph-data").textContent);
  const nodes = new Map();
  const labels = new Map();
  for (const node of data.nodes) {
    nodes.set(node.id, {
      ...node, element: get(node.svgId), timing: node.unitStartup ? "Startup" : "Deferred",
      dependents: [], groups: [],
    });
    labels.set(node.label, (labels.get(node.label) || 0) + 1);
  }
  for (const node of nodes.values()) {
    for (const id of node.dependencies) nodes.get(id).dependents.push(node.id);
    if (node.kind === "configuration") {
      for (const id of node.members) nodes.get(id).groups.push(node.id);
    }
  }

  function append(parent, tag, className, text) {
    const element = document.createElement(tag);
    element.className = className;
    element.textContent = text;
    parent.append(element);
    return element;
  }

  function showList(id, values) {
    const list = get(id);
    list.replaceChildren();
    for (const value of values) append(list, "li", "", value);
  }

  function showTools(prefix, names = []) {
    get(`${prefix}-tools-section`).hidden = !names.length;
    showList(`${prefix}-tools`, names);
  }

  function showTiming(parent, node) {
    append(parent, "span", `status ${node.timing.toLowerCase()}`, node.timing);
  }

  function nodeLink(parent, node, index) {
    const button = append(parent, "button", "node-link", "");
    button.type = "button";
    button.title = node.id;
    if (index !== undefined) append(button, "span", "index", String(index + 1).padStart(2, "0"));
    const name = append(button, "span", "node-name", node.label);
    if (labels.get(node.label) > 1) append(name, "span", "node-identity", node.id);
    showTiming(button, node);
    button.addEventListener("click", () => {
      select(node, true);
      node.element.focus({ preventScroll: true });
      reveal(node);
    });
  }

  function showOverview() {
    const counts = [
      ["node", nodes.size, "Node"],
      ["unit", data.units.length, "Load unit"],
      ["root", data.roots.length, "Root"],
    ];
    for (const [id, count, label] of counts) {
      setText(`${id}-count`, count);
      setText(`${id}s-label`, count === 1 ? label : label + "s");
    }
    get("units-section").hidden = !data.units.length;
    get("inspect-help").hidden = !nodes.size;
    data.units.forEach((unit, index) => {
      const row = append(get("units"), "li", unit.cyclic ? "cyclic" : "", "");
      for (const id of unit.configurations) nodeLink(row, nodes.get(id), index);
    });
    showTools("root", data.rootExtraPackageNames);
  }

  function showLinks(id, ids) {
    const list = get(id);
    list.replaceChildren();
    if (!ids.length) append(list, "li", "none", "None");
    ids.forEach((target, index) => {
      const row = append(list, "li", "", "");
      nodeLink(row, nodes.get(target), id === "members" ? index : undefined);
    });
  }

  // Only these parser tags and explicitly checked attributes may reach the DOM.
  const docTags = new Set(["p", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "blockquote", "em", "strong", "a", "code", "hr", "br"]);
  const renderDoc = (parent, tokens) => {
    const stack = [parent];
    for (const token of tokens) {
      if (token.hidden) continue;
      if (token.nesting === -1) { stack.pop(); continue; }
      const container = stack[stack.length - 1];
      if (token.type === "inline") { renderDoc(container, token.children); continue; }
      if (token.type === "softbreak") { container.append(document.createTextNode("\n")); continue; }
      if (token.type === "fence" || token.type === "code_block") {
        const pre = document.createElement("pre");
        const code = document.createElement("code");
        code.textContent = token.content;
        pre.append(code);
        container.append(pre);
        continue;
      }
      if (!docTags.has(token.tag)) {
        container.append(document.createTextNode(token.type === "image" ? `[Image: ${token.content}]` : token.content));
        continue;
      }
      const element = document.createElement(token.tag === "a" ? "span" : token.tag);
      if (token.tag === "a") {
        const href = token.attrs.href || "";
        // No base URL: relative, protocol-relative and file links stay inert.
        let url;
        try { url = new URL(href); } catch {}
        if (url && ["http:", "https:", "mailto:"].includes(url.protocol)) {
          const link = document.createElement("a");
          link.href = url.href;
          link.target = "_blank";
          link.rel = "noopener noreferrer";
          container.append(link);
          stack.push(link);
          continue;
        }
      }
      if (token.tag === "ol" && Number.isInteger(token.attrs.start)) element.start = token.attrs.start;
      if (!token.nesting) element.textContent = token.content;
      container.append(element);
      if (token.nesting === 1) stack.push(element);
    }
  };

  function renderDetails(node) {
    setText("node-label", node.label);
    const group = node.kind === "configuration";
    setText("identity-heading", group ? "Configuration occurrence ID (internal)" : "Package output identity");
    setText("identity", node.id);
    setText("unit-id", node.unitId);
    const doc = get("doc");
    doc.replaceChildren();
    if (node.docTokens?.length) renderDoc(doc, node.docTokens);
    else doc.textContent = node.doc === "" ? "Documentation is an empty string." : node.doc ?? "No documentation supplied for this node.";

    const badges = get("badges");
    badges.replaceChildren();
    append(badges, "span", "badge", group ? "Configuration group" : "Package");
    if (node.root) append(badges, "span", "badge", "Root");
    if (node.cyclic) append(badges, "span", "badge", "Cyclic unit");
    showTiming(badges, node);

    setText("unit-demand", node.unitStartup ? "Required" : "Not required");
    get("package-row").hidden = group;
    setText("package-demand", node.physicalStartup ? "Required" : "Not required");
    get("startup").hidden = !group && node.unitStartup === node.physicalStartup;
    setText("startup", group
      ? "Group membership does not declare singleton startup demand."
      : "Another unit loads this package at startup. This does not imply a standalone startup declaration.");
    showLinks("dependencies", node.dependencies);
    for (const id of ["dependents", "members", "groups"]) {
      const visible = id === "members" ? group : node[id].length > 0;
      get(`${id}-section`).hidden = !visible;
      if (visible) showLinks(id, node[id]);
    }
    showTools("node", node.extraPackageNames);
    showList("origins", node.origins);
  }

  // Graphviz owns the geometry. Keep its text and add the icon and timing
  // inside the space reserved by the DOT margins, in viewBox coordinates.
  function decorate({ element, kind, timing, root }, bounds, label, length) {
    const x = bounds.x + 11;
    const center = bounds.x + bounds.width / 2;
    const y = bounds.y + bounds.height / 2;
    function draw(tag, attrs) {
      const part = document.createElementNS("http://www.w3.org/2000/svg", tag);
      for (const [name, value] of Object.entries(attrs)) part.setAttribute(name, value);
      element.append(part);
      return part;
    }
    element.style.setProperty("--label-offset", `${x + 36 - center}px`);
    // Browser font metrics can differ from Graphviz's build-time fonts.
    if (label) {
      label.setAttribute("class", "label");
      label.setAttribute("x", center);
      label.setAttribute("y", y + 5);
      label.setAttribute("font-size", Math.min(12, 12 * (bounds.width - 58) / length));
      label.style.setProperty("--compact-size", `${Math.min(19, 12 * (bounds.width - 14) / length)}px`);
    }
    draw("rect", { class: "tile", x, y: y - 13, width: 26, height: 26, rx: 6 });
    draw("use", { href: `#${kind}-icon`, x: x + 5, y: y - 8, width: 16, height: 16 });
    draw("circle", { class: timing.toLowerCase(), cx: x + 39, cy: y + 10, r: 2.5 });
    draw("text", { class: "timing", x: center, y: y + 13.5 }).textContent = timing + (root ? " · Root" : "");
  }

  let current = null;
  let pinned = false;
  let overviewScroll = 0;
  function highlight(node, active) {
    node.element.classList.toggle("selected", active);
    node.element.setAttribute("aria-pressed", String(active && pinned));
    for (const edge of viewport.querySelectorAll(`.edge.${node.svgId}`)) {
      edge.classList.toggle("highlight", active);
    }
  }

  function select(node, pin = false) {
    if (pinned && node && !pin) return;
    const inspector = get("inspector");
    if (!current && node) overviewScroll = inspector.scrollTop;
    if (current && current !== node) highlight(current, false);
    pinned = pin;
    get("overview").hidden = !!node;
    get("inspector-content").hidden = !node;
    setText("selection-mode", pinned ? "Pinned" : "Preview");
    if (node) {
      highlight(node, true);
      if (current !== node) renderDetails(node);
    }
    if (current !== node) inspector.scrollTop = node ? 0 : overviewScroll;
    current = node;
  }

  function setupDiagram() {
    // Read all bounding boxes before changing the SVG to avoid repeated layouts.
    const boxes = Array.from(nodes.values(), (node) => {
      const label = node.element.querySelector("text");
      const bounds = node.element.querySelector("path").getBBox();
      return { node, bounds, label, length: label?.getComputedTextLength() || 1 };
    });
    for (const { node, bounds, label, length } of boxes) {
      const { element } = node;
      decorate(node, bounds, label, length);
      const title = element.querySelector("title");
      if (title) title.textContent = node.label;
      element.setAttribute("tabindex", "0");
      element.setAttribute("role", "button");
      element.setAttribute("aria-label", `${node.label}, ${node.kind}, ${node.timing}, ${node.id}. Press Enter to pin details.`);
      element.setAttribute("aria-pressed", "false");
      element.addEventListener("mouseenter", () => select(node));
      element.addEventListener("focus", () => select(node));
      element.addEventListener("click", () => select(node, true));
      element.addEventListener("keydown", (event) => {
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          select(node, true);
        }
      });
    }
    get("clear-selection").addEventListener("click", () => select(null));
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape") select(null);
      if (event.key === "/" && !event.metaKey && !event.ctrlKey && !event.altKey && event.target !== get("search")) {
        event.preventDefault();
        get("search").focus();
      }
    });
  }

  function setupSearch() {
    const search = get("search");
    const next = get("next-match");
    let matches = [];
    let index = -1;
    function nextMatch() {
      if (!matches.length) return;
      index = (index + 1) % matches.length;
      select(matches[index], true);
      reveal(matches[index]);
      setText("search-status", `${index + 1} of ${matches.length}`);
    }
    search.addEventListener("input", (event) => {
      const query = event.target.value.trim().toLocaleLowerCase();
      matches = [];
      index = -1;
      for (const node of nodes.values()) {
        const match = query && [node.label, node.id, node.doc || ""].some((value) => value.toLocaleLowerCase().includes(query));
        node.element.classList.toggle("dimmed", !!query && !match);
        if (match) matches.push(node);
      }
      get("search-shortcut").hidden = !!query;
      next.hidden = next.disabled = !matches.length;
      setText("search-status", query ? `${matches.length} ${matches.length === 1 ? "match" : "matches"}` : "");
    });
    next.addEventListener("click", nextMatch);
    search.addEventListener("keydown", (event) => {
      if (event.key === "Enter") {
        event.preventDefault();
        nextMatch();
      }
    });
  }

  function setupZoom() {
    const svg = viewport.querySelector("svg");
    // Graphviz's viewBox uses points. Convert to CSS pixels for natural scale.
    const width = svg.viewBox.baseVal.width * 4 / 3;
    const height = svg.viewBox.baseVal.height * 4 / 3;
    let zoom = 1;
    let fitting = true;
    function setZoom(value, clientX, clientY) {
      if (!Number.isFinite(value)) return;
      fitting = false;
      const previous = zoom;
      const before = svg.getBoundingClientRect();
      zoom = Math.max(.02, Math.min(5, value));
      svg.classList.toggle("compact", zoom < .75);
      svg.style.width = `${width * zoom}px`;
      svg.style.height = `${height * zoom}px`;
      if (Number.isFinite(clientX) && Number.isFinite(clientY)) {
        // Centering margins change when zoom crosses a viewport boundary.
        const after = svg.getBoundingClientRect();
        viewport.scrollLeft += after.left - clientX + (clientX - before.left) * zoom / previous;
        viewport.scrollTop += after.top - clientY + (clientY - before.top) * zoom / previous;
      }
      setText("zoom-level", `${Math.round(zoom * 100)}%`);
    }
    function fit() {
      const style = getComputedStyle(viewport);
      const availableWidth = viewport.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      const availableHeight = viewport.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
      setZoom(Math.min(1, availableWidth / width, availableHeight / height));
      viewport.scrollTop = viewport.scrollLeft = 0;
      fitting = true;
    }
    function zoomAtCenter(value) {
      const rect = viewport.getBoundingClientRect();
      setZoom(value, rect.left + rect.width / 2, rect.top + rect.height / 2);
    }
    get("zoom-in").addEventListener("click", () => zoomAtCenter(zoom * 1.25));
    get("zoom-out").addEventListener("click", () => zoomAtCenter(zoom / 1.25));
    get("zoom-reset").addEventListener("click", () => zoomAtCenter(1));
    get("zoom-fit").addEventListener("click", fit);
    fit();
    new ResizeObserver(() => { if (fitting) fit(); }).observe(viewport);
    let gestureZoom = null;
    viewport.addEventListener("wheel", (event) => {
      if (!event.ctrlKey || !event.cancelable) return;
      event.preventDefault();
      if (gestureZoom !== null) return;
      const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? viewport.clientHeight : 1;
      const delta = Math.max(-300, Math.min(300, event.deltaY * unit));
      setZoom(zoom * Math.exp(-delta * .002), event.clientX, event.clientY);
    }, { passive: false });
    // Safari exposes trackpad pinch as GestureEvent rather than Ctrl + wheel.
    viewport.addEventListener("gesturestart", (event) => {
      if (!event.cancelable) return;
      event.preventDefault();
      gestureZoom = zoom;
    }, { passive: false });
    viewport.addEventListener("gesturechange", (event) => {
      if (gestureZoom === null || !event.cancelable) return;
      event.preventDefault();
      if (event.scale > 0) setZoom(gestureZoom * event.scale, event.clientX, event.clientY);
    }, { passive: false });
    viewport.addEventListener("gestureend", (event) => {
      if (gestureZoom === null) return;
      if (event.cancelable) event.preventDefault();
      gestureZoom = null;
    }, { passive: false });

    // Search and inspector links can land on tiny nodes in a fitted graph.
    // Leave a manually chosen scale alone, even below the readability threshold.
    return (node) => {
      if (fitting && zoom < .5) setZoom(1);
      node.element.scrollIntoView({ block: "nearest", inline: "nearest" });
    };
  }

  function setupTheme() {
    const button = get("theme");
    let dark = matchMedia("(prefers-color-scheme: dark)").matches;
    function apply() {
      document.documentElement.classList.toggle("dark", dark);
      button.setAttribute("aria-pressed", String(dark));
    }
    button.addEventListener("click", () => { dark = !dark; apply(); });
    apply();
  }

  setupTheme();
  const reveal = nodes.size ? setupZoom() : null;
  showOverview();
  if (nodes.size) {
    setupDiagram();
    setupSearch();
  } else {
    get("empty-graph").hidden = false;
    viewport.hidden = true;
    for (const id of ["zoom-in", "zoom-out", "zoom-reset", "zoom-fit", "search"]) get(id).disabled = true;
  }
})();
