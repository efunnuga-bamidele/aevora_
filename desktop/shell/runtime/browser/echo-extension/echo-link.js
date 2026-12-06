"use strict";
// Builds the aevora-echo: links the ECHO side panel opens (docs/AEVORA-BROWSER.md). The page's
// words travel only as the question, as data: the desktop's handler (aevora-home ask-url) takes
// aevora-echo:ask?q=... alone, keeps at most QUESTION_LIMIT characters, and hands them to ECHO.
// Text is trimmed here first, so nothing is cut off mid-instruction by the handler.
// Shared by panel.js and tools/tests/test-aevora-browser.sh (node), so it touches no browser API.

const QUESTION_LIMIT = 2000; // characters (code points), as aevora-home's QUESTION_LIMIT

const ACTIONS = {
  summarise: (language) => `Summarise this web page in a few short paragraphs, in ${language}.`,
  explain: (language) => `Explain this in simple words, in ${language}:`,
  translate: (language) => `Translate this into ${language}:`,
};

// Readable text: well-formed (no lone surrogates, which encodeURIComponent refuses), no control
// or invisible characters, runs of spaces and blank lines folded.
function tidy(text) {
  return String(text || "")
    .toWellFormed()
    .replace(/[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u200B-\u200F\u2028-\u202E\u2060-\u206F\uFEFF]/g, " ")
    .replace(/[ \t\u00A0]+/g, " ")
    .replace(/ *\n[ \n]*/g, "\n")
    .trim();
}

// The first `limit` characters, counted as the handler counts them (code points).
function cut(text, limit) {
  const chars = Array.from(text);
  if (chars.length <= limit) return text;
  return chars.slice(0, Math.max(0, limit - 1)).join("").trimEnd() + "\u2026";
}

// The question for one of the panel's actions. `page` is { title, text } for "summarise" and
// { text } (the selection) for "explain" and "translate"; `language` names the reply's language.
function buildQuestion(action, page, language) {
  const intro = ACTIONS[action];
  if (!intro) throw new Error("unknown action: " + action);
  const lead = intro(tidy(language) || "English");
  const title = action === "summarise" ? cut(tidy(page && page.title), 200) : "";
  const head = title ? `${lead}\nTitle: ${title}\n\n` : `${lead}\n\n`;
  const body = tidy(page && page.text);
  if (!body) return "";
  return head + cut(body, QUESTION_LIMIT - Array.from(head).length);
}

function askLink(question) {
  return "aevora-echo:ask?q=" + encodeURIComponent(question);
}

if (typeof module !== "undefined") module.exports = { QUESTION_LIMIT, ACTIONS, tidy, cut, buildQuestion, askLink };
