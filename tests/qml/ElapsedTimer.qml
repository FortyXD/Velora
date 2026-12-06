import QtQuick
QtObject {
    property double start: Date.now()
    function elapsedMs() { return Date.now() - start; }
    function restart() { start = Date.now(); }
}
