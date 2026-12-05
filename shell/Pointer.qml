pragma Singleton
import QtQuick
import Quickshell

// Hover moves the selection only when the pointer itself moves. When a list
// scrolls or reloads under a resting pointer, Qt reports hover over whatever
// item is now under it, which would steal the keyboard selection.
Singleton {
    id: root

    property real lastX: -1
    property real lastY: -1

    // True when the pointer is at a new scene position (and remembers it).
    // The first event after a (re)start only records the position: it may come
    // from a list moving under a pointer that has not moved.
    function moved(item, x, y) {
        const p = item.mapToItem(null, x, y);
        const first = lastX < 0;
        if (!first && Math.abs(p.x - lastX) < 1 && Math.abs(p.y - lastY) < 1)
            return false;
        lastX = p.x;
        lastY = p.y;
        return !first;
    }
}
