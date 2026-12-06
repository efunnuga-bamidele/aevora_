"use strict";
// The question leaves the browser only as an aevora-echo: link. The desktop's handler
// (aevora-home ask-url) accepts the "ask" action alone and hands the question to ECHO as data.
// Chromium opens the link without asking because policy allows aevora-echo from this
// extension's own origin only; web pages that try it still get Chromium's prompt.
const form = document.getElementById("ask");
const box = document.getElementById("question");
const status = document.getElementById("status");

form.addEventListener("submit", (event) => {
  event.preventDefault();
  const question = box.value.trim();
  if (!question) {
    box.focus();
    return;
  }
  window.location.href = "aevora-echo:ask?q=" + encodeURIComponent(question);
  status.textContent = "ECHO is opening. Your question is copied: paste it into ECHO.";
  box.value = "";
});

box.addEventListener("keydown", (event) => {
  if (event.key === "Enter" && !event.shiftKey) {
    event.preventDefault();
    form.requestSubmit();
  }
});
