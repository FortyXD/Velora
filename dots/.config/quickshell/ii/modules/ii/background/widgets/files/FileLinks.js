.pragma library

// Only local files and folders can be pinned or opened by a file widget.
function localUrl(value) {
    const raw = String(value ?? "");
    const prefix = /^file:\/\/(?:localhost)?(?=\/)/i.exec(raw);
    if (!prefix) return "";
    try {
        const path = decodeURIComponent(raw.substring(prefix[0].length));
        if (path.includes("\0")) return "";
        const parts = [];
        for (const part of path.split("/")) {
            if (part === "..") parts.pop();
            else if (part && part !== ".") parts.push(part);
        }
        return "file:///" + parts.map(encodeURIComponent).join("/");
    } catch (error) {
        return "";
    }
}

function label(url) {
    return decodeURIComponent(url.split("/").pop() || "/");
}

// Wayland sends the URI data on drop. Accept the offered format and choose a non-moving action.
function acceptDrop(event) {
    if (!event.hasUrls || !(event.supportedActions & (Qt.LinkAction | Qt.CopyAction))) {
        event.accepted = false;
        return false;
    }
    event.accept((event.supportedActions & Qt.LinkAction) ? Qt.LinkAction : Qt.CopyAction);
    return true;
}

function add(links, urls) {
    const existing = new Set(links.map(entry => localUrl(entry.url)));
    const added = [];
    for (const item of urls) {
        const url = localUrl(item);
        if (url && !existing.has(url)) {
            existing.add(url);
            added.push({url, label: label(url)});
        }
    }
    return added.length ? links.concat(added) : links;
}

function restore(entries) {
    const links = [];
    const seen = new Set();
    for (const entry of Array.isArray(entries) ? entries : []) {
        const url = localUrl(entry?.url);
        if (!url || seen.has(url)) continue;
        const title = typeof entry.label === "string" ? entry.label.trim() : "";
        links.push({url, label: title || label(url)});
        seen.add(url);
    }
    return links;
}

function edit(links, operation, urls, value) {
    if (!Array.isArray(urls)) return links;
    if (operation === "add") return add(links, urls);
    const url = localUrl(urls[0]);
    const index = links.findIndex(entry => entry.url === url);
    if (index < 0) return links;
    if (operation === "remove") return links.filter(entry => entry.url !== url);
    const updated = links.slice();
    if (operation === "rename" && typeof value === "string" && value.trim()) {
        updated[index] = {url, label: value.trim()};
    } else if (operation === "move" && (value === -1 || value === 1)
            && index + value >= 0 && index + value < links.length) {
        updated.splice(index + value, 0, updated.splice(index, 1)[0]);
    } else return links;
    return updated;
}
