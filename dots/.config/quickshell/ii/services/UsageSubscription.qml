import QtQuick

// A consumer contributes exactly once while active, including destruction during sampling.
QtObject {
    id: root
    required property var service
    required property bool active
    property string counter: "users"
    property bool subscribed: false
    property bool ready: false
    function sync() {
        if (!ready || !service || active === subscribed) return;
        service[counter] += active ? 1 : -1;
        subscribed = active;
    }
    onActiveChanged: sync()
    Component.onCompleted: { ready = true; sync(); }
    Component.onDestruction: {
        ready = false;
        if (subscribed && service) {
            subscribed = false;
            service[counter]--;
        }
    }
}
