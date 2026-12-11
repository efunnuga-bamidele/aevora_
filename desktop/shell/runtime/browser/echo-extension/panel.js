"use strict";
// The ECHO side panel (docs/AEVORA-BROWSER.md). Questions leave the browser only as an
// aevora-echo: link built by echo-link.js; the desktop's handler (aevora-home ask-url) accepts the
// "ask" action alone and hands the question to ECHO as data. Chrome (and Chromium) opens the link without
// asking because policy allows aevora-echo from this extension's own origin only; web pages that
// try it still get the browser's prompt.
// Page text is read only when the person presses one of the page actions, from the tab in front,
// through activeTab (granted when they click the ECHO button while that page is open) and
// scripting. The extension has no site access otherwise; the function it runs returns text only.
/* global askLink, buildQuestion */
const PAGE_TEXT_LIMIT = 20000; // characters read from a page; echo-link.js trims to what ECHO takes
const form = document.getElementById("ask");
const box = document.getElementById("question");
const status = document.getElementById("status");

function send(question, note) {
  window.location.href = askLink(question);
  status.textContent = note;
}

// Runs inside the page (chrome.scripting): its title, visible text and the selection, as text.
function readPage(limit) {
  const clip = (value) => String(value || "").slice(0, limit);
  return {
    title: clip(document.title),
    text: clip(document.body ? document.body.innerText : ""),
    selection: clip(window.getSelection()),
  };
}

async function pageText() {
  const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  if (!tab || tab.id === undefined) throw new Error("no tab");
  const [frame] = await chrome.scripting.executeScript({
    target: { tabId: tab.id }, func: readPage, args: [PAGE_TEXT_LIMIT],
  });
  if (!frame || !frame.result) throw new Error("no text");
  return frame.result;
}

function replyLanguage() {
  const code = navigator.language || "en-GB";
  try {
    return new Intl.DisplayNames([code], { type: "language" }).of(code) || "English";
  } catch (e) {
    return "English";
  }
}

for (const button of document.querySelectorAll("button[data-action]")) {
  button.addEventListener("click", async () => {
    const action = button.dataset.action;
    status.textContent = "";
    let page;
    try {
      page = await pageText();
    } catch (e) {
      status.textContent = "ECHO can read a page once you click the ECHO button in the toolbar "
        + "while that page is open. Then try again.";
      return;
    }
    const source = action === "summarise" ? { title: page.title, text: page.text } : { text: page.selection };
    const question = buildQuestion(action, source, replyLanguage());
    if (!question) {
      status.textContent = action === "summarise" ? "This page has no text ECHO can read."
        : "Select some words on the page first.";
      return;
    }
    send(question, "ECHO is opening with the text copied: paste it into ECHO.");
  });
}

form.addEventListener("submit", (event) => {
  event.preventDefault();
  const question = box.value.trim();
  if (!question) {
    box.focus();
    return;
  }
  send(question, "ECHO is opening. Your question is copied: paste it into ECHO.");
  box.value = "";
});

box.addEventListener("keydown", (event) => {
  if (event.key === "Enter" && !event.shiftKey) {
    event.preventDefault();
    form.requestSubmit();
  }
});
