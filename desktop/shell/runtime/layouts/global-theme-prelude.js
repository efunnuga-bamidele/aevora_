// Prelude for the Global Theme layout: the desktop uses the image wallpaper plugin,
// whose default picture comes from the theme's [Wallpaper] setting (Novrin).
var novrinDesktops = desktopsForActivity(currentActivity());
for (var novrinD = 0; novrinD < novrinDesktops.length; novrinD++) {
    novrinDesktops[novrinD].wallpaperPlugin = "org.kde.image";
}
