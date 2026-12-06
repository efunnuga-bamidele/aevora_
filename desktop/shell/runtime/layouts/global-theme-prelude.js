// Prelude for the Global Theme layout: the desktop uses the image wallpaper plugin,
// whose default picture comes from the theme's [Wallpaper] setting (Aevora).
var aevoraDesktops = desktopsForActivity(currentActivity());
for (var aevoraD = 0; aevoraD < aevoraDesktops.length; aevoraD++) {
    aevoraDesktops[aevoraD].wallpaperPlugin = "org.kde.image";
}
