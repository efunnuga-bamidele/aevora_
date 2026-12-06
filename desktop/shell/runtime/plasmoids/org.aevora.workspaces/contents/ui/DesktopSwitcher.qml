// Desktop switching through Plasma's Pager model. Kept in its own file and loaded through a
// Loader so that a missing or renamed pager module cannot take the whole plasmoid down.
import QtQuick
import plasma.applet.org.kde.plasma.pager as Pager

Pager.PagerModel {
    enabled: true
    pagerType: Pager.PagerModel.VirtualDesktops
    function switchTo(index) { changePage(index); }
}
