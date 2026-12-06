# Workspace previews

In **Settings → Bar → Layout**, select the **Workspaces** widget. The same options
are available in the panel's edit drawer.

- **Show workspace previews** controls hover miniatures only. Workspace buttons,
  application icons, clicking, and scrolling to switch workspaces remain usable
  when previews are off.
- **Preview behavior → Interactive** lets the pointer enter the miniature to
  select a window. A short grace period allows crossing the gap. Optionally hide
  the preview on fast movement away from the panel; a lower speed threshold makes
  this more sensitive.
- **Preview behavior → Panel only** retains an already open miniature anywhere
  on that monitor's panel. It closes immediately, without a grace period or exit
  animation, when the pointer leaves the panel, including toward the miniature.
  Moving to another monitor's panel does not retain it. The miniature cannot be
  entered in this mode. Merely hovering elsewhere on the panel never opens it.

Hover over a workspace containing windows to open its preview.
The panel boundary is its actual content rectangle, not the larger auto-hide
activation strip or decorative rounded corners. This applies to all four panel
edges and floating panels.

Dependent options appear only when applicable. Changing modes or disabling
previews does not reset the saved flick preference or speed threshold.

## Window thumbnails in memory

**Settings → Advanced → Resources → Keep window previews in memory** is on by
default. Alt+Tab, workspace previews and the dock share one thumbnail per open
window. Alt+Tab shows the same selection on every connected monitor. The shell
prepares a thumbnail when the window opens and refreshes it when the
window changes size or loses focus. A popup can show the saved image while acquiring a fresh
frame. Closing a window releases its thumbnail. Locking the screen clears the
cache, and unlocking starts a new capture pass.

The bar, dock and Alt+Tab request the same minimum capture resolution, even
when the first card is small. At display scales up to 200%, a saved image fits
within 720 × 720 pixels. A 16:9 window uses about 1.1 MiB of pixel data.
On higher-density displays the cache can grow to 1024 × 768 pixels (3 MiB)
per window. Qt textures and temporary capture buffers use additional memory.
Turning the switch off releases the pinned thumbnails and restores on-demand
capture with a short cache of up to eight recently previewed windows.

## Configuration

```json
{
  "resources": {
    "keepWindowPreviews": true
  },
  "bar": {
    "workspaces": {
      "showPreviews": true,
      "hidePreviewOnLeave": false,
      "hidePreviewOnFlick": true,
      "flickSpeed": 370
    }
  }
}
```

## Tests

`python -m unittest discover -s tests -p 'test_workspace_preview*.py'`

`python -m unittest discover -s tests -p test_window_thumbnails.py`

Tests execute the production popup state/timers and catalog/options form with
Qt Quick Test. Real Qt pointer events cover all four panel edges, movement to
other panel areas, cancellation, mode changes, disabled previews, and unchanged
owner-controlled popups. Compositor-specific rendering is replaced in these
isolated tests; this is not a physical multi-monitor or auto-hide end-to-end test.
