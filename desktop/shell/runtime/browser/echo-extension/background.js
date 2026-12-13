"use strict";
// The ECHO button in the toolbar opens the side panel (docs/NOVRIN-BROWSER.md).
chrome.sidePanel.setPanelBehavior({ openPanelOnActionClick: true }).catch(() => {});
