// jira: a side panel listing my open Jira issues (opened from the tab bar's
// Jira button in tabs-plus, shown in "buoyancy" spaces).
//
// Data: Jira Cloud REST (POST /rest/api/3/search/jql), basic auth with an
// Atlassian API token. Credentials come from JIRA_EMAIL / JIRA_API_TOKEN in
// ~/.secrets.env (rendered from 1Password by `refresh-secrets`), so nothing
// secret lives in this repo.
import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { theme, readTextFile, home } from "herdr";

const SITE = "https://buoyancy.atlassian.net";
const STATUSES = ["In Progress", "To Do"]; // also the display order
// Epics are excluded as rows (they are roadmap items); they become group headers.
const JQL = `assignee = currentUser() AND issuetype != Epic AND status in (${STATUSES.map(s => `"${s}"`).join(", ")}) ORDER BY updated DESC`;
const NO_EPIC = "__none__";
const SECRETS = () => `${home()}/.secrets.env`;
const REFRESH_MS = 5 * 60 * 1000;

// `export NAME="value"` lines. (Mods have no process.env.)
async function credentials() {
  const text = (await readTextFile(SECRETS())) ?? "";
  const vars = {};
  for (const m of text.matchAll(/^\s*(?:export\s+)?([A-Z_][A-Z0-9_]*)=["']?(.*?)["']?\s*$/gm)) vars[m[1]] = m[2];
  const email = vars.JIRA_EMAIL;
  const token = vars.JIRA_API_TOKEN;
  if (!email || !token) throw new Error("No Jira credentials: JIRA_EMAIL / JIRA_API_TOKEN missing from ~/.secrets.env (run refresh-secrets).");
  return { email, token };
}

// UTF-8 bytes of a string. QuickJS has no TextEncoder.
function utf8(str) {
  const out = [];
  for (const ch of str) {
    const c = ch.codePointAt(0);
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return out;
}

// QuickJS has no btoa either.
function base64(str) {
  const bytes = utf8(str), abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  let out = "";
  for (let i = 0; i < bytes.length; i += 3) {
    const [a, b = 0, c = 0] = [bytes[i], bytes[i + 1], bytes[i + 2]], n = (a << 16) | (b << 8) | c;
    out += abc[n >> 18] + abc[(n >> 12) & 63] + (i + 1 < bytes.length ? abc[(n >> 6) & 63] : "=") + (i + 2 < bytes.length ? abc[n & 63] : "=");
  }
  return out;
}

async function load() {
  const { email, token } = await credentials();
  const res = await fetch(`${SITE}/rest/api/3/search/jql`, {
    method: "POST",
    headers: { Authorization: `Basic ${base64(`${email}:${token}`)}`, Accept: "application/json", "Content-Type": "application/json" },
    body: JSON.stringify({ jql: JQL, fields: ["summary", "status", "issuetype", "priority", "parent"], maxResults: 100 }),
  });
  if (!res.ok) throw new Error(res.status === 401 ? "Jira rejected the credentials (401): check JIRA_EMAIL / JIRA_API_TOKEN." : `Jira returned ${res.status}: ${(await res.text()).slice(0, 200)}`);
  const issues = ((await res.json()).issues ?? []).map(i => {
    const p = i.fields.parent;
    return {
      key: i.key, summary: i.fields.summary, status: i.fields.status?.name ?? "?",
      type: i.fields.issuetype?.name ?? "", priority: i.fields.priority?.name ?? "", url: `${SITE}/browse/${i.key}`,
      parent: p ? { key: p.key, summary: p.fields?.summary ?? p.key, isEpic: p.fields?.issuetype?.name === "Epic" } : null,
    };
  });
  return group(issues);
}

const rank = s => { const r = STATUSES.indexOf(s); return r < 0 ? STATUSES.length : r; };

// Group by epic. A sub-task's parent is a task, so it inherits that task's epic
// when the task is in the list too; otherwise it groups under the task itself.
function group(issues) {
  const byKey = new Map(issues.map(i => [i.key, i]));
  const epicOf = i => {
    if (!i.parent) return null;
    if (i.parent.isEpic) return i.parent;
    const up = byKey.get(i.parent.key);
    return up?.parent?.isEpic ? up.parent : i.parent;
  };
  const groups = new Map();
  for (const i of issues) {
    const e = epicOf(i), id = e?.key ?? NO_EPIC;
    if (!groups.has(id)) groups.set(id, { id, summary: e?.summary ?? "No epic", url: e ? `${SITE}/browse/${e.key}` : null, issues: [] });
    groups.get(id).issues.push(i);
  }
  const list = [...groups.values()];
  for (const g of list) { g.issues.sort((a, b) => rank(a.status) - rank(b.status)); g.best = rank(g.issues[0].status); } // stable: updated-desc within a status
  // Epics with in-progress work first, then by size; "No epic" last.
  return list.sort((a, b) => (a.id === NO_EPIC) - (b.id === NO_EPIC) || a.best - b.best || b.issues.length - a.issues.length);
}

// Status -> theme color, by Jira's status category where the name is unknown.
function statusColor(t, s) {
  const n = s.toLowerCase();
  if (n.includes("progress")) return t.working;
  if (n.includes("review")) return t.ansi5;
  if (n.includes("block")) return t.blocked;
  if (n.includes("done")) return t.done;
  return t.muted;
}

export default class Jira extends View {
  init(_props, cx) {
    this.groups = [];
    this.collapsed = new Set(); // group ids; everything starts expanded
    this.error = null;
    this.loading = true;
    this.loaded = null;
    this.refresh(cx);
    cx.timer.every(REFRESH_MS, cx => this.refresh(cx));
  }

  // Async work must run in cx.spawn: its cx stays valid for cx.notify() after
  // the await, which the caller's cx does not.
  refresh(cx) {
    this.loading = true; cx.notify();
    cx.spawn(async cx => {
      try { this.groups = await load(); this.error = null; this.loaded = new Date(); }
      catch (e) { this.error = String(e?.message ?? e); }
      this.loading = false; cx.notify();
    });
  }

  row(t, i) {
    return h_flex().id(`issue-${i.key}`).min_h(44).flex_none().px(8).py(6).gap(10).items_center().rounded(7)
      .when(Boolean(i.url), e => e.cursor_pointer().hover(s => s.bg(t.hover)).on_click((_e, cx) => cx.open_url(i.url)))
      .child(v_flex().flex_1().min_w(0).gap(2)
        .child(h_flex().gap(6).items_center().text_size(11).text_color(t.dim)
          .child(div().font_semibold().text_color(t.muted).child(i.key))
          .child(div().child(i.type))
          .child(div().child(i.priority)))
        .child(div().truncate().child(i.summary)))
      .child(div().flex_none().px(6).py(1).rounded(4).border_1().border_color(t.border).text_size(10).text_color(statusColor(t, i.status)).child(i.status));
  }

  header(t, g) {
    const open = !this.collapsed.has(g.id);
    const count = g.issues.length, active = g.issues.filter(i => rank(i.status) === 0).length;
    return h_flex().id(`epic-${g.id}`).h(34).flex_none().px(6).gap(6).items_center().rounded(7).cursor_pointer().hover(s => s.bg(t.hover))
      .on_click((_e, cx) => { open ? this.collapsed.add(g.id) : this.collapsed.delete(g.id); cx.notify(); })
      .child(div().w(12).flex_none().text_color(t.dim).child(open ? "▾" : "▸"))
      .child(div().flex_1().min_w(0).truncate().font_semibold().text_color(g.url ? t.foreground : t.muted).child(g.summary))
      .when(active > 0, e => e.child(div().flex_none().text_size(10).text_color(t.working).child(`● ${active}`)))
      .child(div().flex_none().px(5).rounded(4).border_1().border_color(t.border).text_size(10).text_color(t.muted).child(String(count)))
      .when(Boolean(g.url), e => e.child(div().id(`epic-open-${g.id}`).flex_none().px(4).rounded(4).text_size(11).text_color(t.dim).hover(s => s.bg(t.border))
        .on_click((_e, cx) => { cx.stop_propagation(); cx.open_url(g.url); }).child(g.id)));
  }

  render(cx) {
    const t = theme();
    const time = this.loaded ? `${this.loaded.getHours()}:${String(this.loaded.getMinutes()).padStart(2, "0")}` : "";
    return v_flex().id("jira").size_full().min_h(0).rounded(10).overflow_hidden().bg(t.background).border_1().border_color(t.border).text_color(t.foreground).text_size(13)
      .child(h_flex().h(42).flex_none().px(14).gap(8).items_center().border_b(1).border_color(t.border)
        .child(div().font_semibold().child("Jira"))
        .child(div().px(5).py(1).rounded(4).border_1().border_color(t.border).text_size(10).text_color(t.muted).child(`${this.groups.reduce((n, g) => n + g.issues.length, 0)} open`))
        .child(div().flex_1())
        .child(div().text_size(11).text_color(t.dim).child(this.loading ? "Loading…" : time))
        .child(div().id("jira-refresh").px(6).py(2).rounded(5).cursor_pointer().text_color(t.muted).hover(s => s.bg(t.hover)).on_click((_e, cx) => this.refresh(cx)).child("↻")))
      .when(Boolean(this.error), e => e.child(div().px(14).py(8).text_size(12).text_color(t.blocked).child(this.error)))
      .child(div().flex_1().min_h(0).relative()
        .child(v_flex().id("jira-list").absolute().inset_0().overflow_y_scroll().p(6).gap(2)
          .children(this.groups.flatMap(g => [this.header(t, g), ...(this.collapsed.has(g.id) ? [] : g.issues.map(i => this.row(t, i).pl(24)))]))
          .when(!this.loading && !this.error && this.groups.length === 0, e => e.child(div().px(8).py(6).text_color(t.dim).child("No open issues")))));
  }
}
