// Draws dictionary entries. Dictionary files are untrusted: every node is built with
// createElement and an allowlist, and the page's CSP blocks all loading.
"use strict";

const ALLOWED_TAGS = new Set(
  ("div span ol ul li ruby rt rp table thead tbody tfoot tr th td br details summary " +
    "sub sup b i em strong u mark").split(" "),
);
const MAX_DEPTH = 40;
const SMALL_KANA = new Set("ゃゅょぁぃぅぇぉゎャュョァィゥェォヮ");

function element(tag, className, ...children) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  node.append(...children);
  return node;
}

// MARK: Pitch accent

function splitMorae(reading) {
  const morae = [];
  for (const kana of reading) {
    if (SMALL_KANA.has(kana) && morae.length) morae[morae.length - 1] += kana;
    else morae.push(kana);
  }
  return morae;
}

/// 0: low, then high with no drop. 1: high, then drop. n: low, high through n, then drop.
function isHigh(index, position) {
  if (position === 0) return index > 0;
  if (position === 1) return index === 0;
  return index > 0 && index < position;
}

function pitchAccent(reading, position) {
  const morae = splitMorae(reading);
  const nodes = morae.map((mora, index) => {
    const node = element("span", "mora", mora);
    if (isHigh(index, position)) node.classList.add("high");
    if (position > 0 && index === Math.min(position, morae.length) - 1) node.classList.add("drop");
    return node;
  });
  const node = element("span", "", ...nodes);
  node.title = `Pitch accent [${position}]`;
  return node;
}

// MARK: Structured content

function applyStyle(node, style) {
  if (!style || typeof style !== "object") return;
  // In file order: shorthand and longhand properties override each other.
  for (const [key, value] of Object.entries(style)) {
    if (!/^[a-zA-Z]+$/.test(key)) continue;
    if (typeof value === "string") node.style[key] = value;
    else if (typeof value === "number") {
      // Unitless where CSS allows it (fontWeight, lineHeight), pixels otherwise.
      node.style[key] = String(value);
      if (value !== 0 && !node.style[key]) node.style[key] = `${value}px`;
    }
  }
}

function structuredContent(content, depth = 0) {
  if (content == null || typeof content === "boolean") return [];
  if (typeof content === "string" || typeof content === "number") return [String(content)];
  if (depth > MAX_DEPTH) return ["…"];
  if (Array.isArray(content)) return content.flatMap((item) => structuredContent(item, depth + 1));
  if (typeof content !== "object") return [];
  if (content.type === "structured-content") return structuredContent(content.content, depth + 1);
  if (typeof content.text === "string" && content.tag === undefined && content.content === undefined) {
    return [content.text];
  }

  const tag = typeof content.tag === "string" ? content.tag : "span";
  if (tag === "img" || content.type === "image") {
    return [element("span", "image", `[${content.title || content.alt || "image"}]`)];
  }
  if (tag === "br") return [document.createElement("br")];

  const node = element(
    ALLOWED_TAGS.has(tag) ? tag : "span", tag === "a" ? "link" : "",
    ...structuredContent(content.content, depth + 1),
  );
  applyStyle(node, content.style);
  for (const name of ["title", "lang"]) {
    if (typeof content[name] === "string") node[name] = content[name];
  }
  for (const name of ["colSpan", "rowSpan"]) {
    if (tag.startsWith("t") && Number.isInteger(content[name])) node[name] = content[name];
  }
  return [node];
}

function glossary(json) {
  let items;
  try { items = JSON.parse(json); } catch { items = [json]; }
  if (!Array.isArray(items)) items = [items];
  const node = element("div", "glossary");
  node.append(...items.map((item) => element("div", "", ...structuredContent(item))));
  return node;
}

// MARK: Entries

function pills(items) {
  return element("div", "pills", ...items.map(([kind, text, title]) => {
    const node = element("span", `pill ${kind}`, text);
    if (title) node.title = title;
    return node;
  }));
}

function entry(match) {
  const positions = match.pitches.flatMap((pitch) => pitch.positions);
  const reading = match.reading || match.expression;
  const word = element("h2", "", match.expression);
  const heading = element("div", "", word);
  if (positions.length) {
    heading.prepend(element("div", "reading", pitchAccent(reading, positions[0])));
  } else if (reading !== match.expression) {
    heading.prepend(element("div", "reading", reading));
  }
  heading.lang = "ja";

  const header = element("header", "", heading);
  const facts = [
    ...[...new Set(positions)].map((position) => ["pitch", `［${position}］`, "Pitch accent"]),
    ...match.frequencies.map((item) => ["frequency", `Freq: ${item.display}`, item.dictionary]),
  ];
  if (facts.length) header.append(pills(facts));

  const node = element("article", "", header);
  const tags = [
    ...match.rules.map((rule) => ["rule", rule]),
    ...[...new Set([...match.defTags, ...match.termTags])].map((tag) => ["tag", tag]),
  ];
  if (tags.length) node.append(pills(tags));
  node.append(glossary(match.glossaryJSON));
  node.append(element("footer", "", [
    match.dictionary, ...(match.trace.length ? [match.trace.join(" ← ")] : []),
    `matched “${match.matchedText}”`,
  ].join(" · ")));
  return node;
}

/// Called from Swift.
function render(matches) {
  document.querySelector("main").replaceChildren(...matches.map(entry));
  scrollTo(0, 0);
}
