// Aevora, Dec 2026: the focused window gets a thin outline in the accent colour, so snapped
// windows are easy to tell apart (Dele, 6 Dec); other windows have none. Desktops that set the
// outline off by hand earlier that day get the new default. Plasma runs this once per user;
// KWin picks it up at the next login.
const corners = ConfigFile("kwinrc", "Round-Corners");
corners.writeEntry("ActiveOutlineUsePalette", true);
corners.writeEntry("ActiveOutlinePalette", 12);  // QPalette::Highlight: the accent colour
corners.writeEntry("ActiveOutlineAlpha", 110);
corners.writeEntry("OutlineThickness", 1);
corners.writeEntry("InactiveOutlineAlpha", 0);
corners.writeEntry("InactiveOutlineThickness", 0);
