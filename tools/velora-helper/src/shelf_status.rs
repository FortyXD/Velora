//! Report available pinned files, watching their directories instead of polling or reading file data.
use anyhow::Result;
use gio::{glib, prelude::*};
use std::{
    cell::RefCell,
    collections::{BTreeMap, BTreeSet},
    path::{Path, PathBuf},
    process::ExitCode,
    rc::Rc,
};

struct Watcher {
    files: BTreeMap<String, PathBuf>,
    monitors: BTreeMap<PathBuf, gio::FileMonitor>,
    previous: Option<BTreeMap<String, &'static str>>,
    scheduled: bool,
}

fn refresh(watcher: &Rc<RefCell<Watcher>>) {
    let mut state = watcher.borrow_mut();
    state.scheduled = false;
    // For an unplugged drive watch the closest existing parent, then advance as it returns.
    let parents: BTreeSet<_> = state
        .files
        .values()
        .filter_map(|path| {
            path.ancestors()
                .skip(1)
                .find(|parent| parent.is_dir())
                .map(Path::to_owned)
        })
        .collect();
    state.monitors.retain(|dir, _| parents.contains(dir));
    for dir in parents {
        if state.monitors.contains_key(&dir) {
            continue;
        }
        let Ok(monitor) = gio::File::for_path(&dir).monitor_directory(
            gio::FileMonitorFlags::WATCH_MOVES,
            None::<&gio::Cancellable>,
        ) else {
            continue;
        };
        let weak = Rc::downgrade(watcher);
        monitor.connect_changed(move |_, first, second, event| {
            if matches!(
                event,
                gio::FileMonitorEvent::Changed | gio::FileMonitorEvent::ChangesDoneHint
            ) {
                return;
            }
            let Some(watcher) = weak.upgrade() else {
                return;
            };
            let affected = [first.path(), second.and_then(|file| file.path())]
                .into_iter()
                .flatten()
                .any(|updated| {
                    watcher
                        .borrow()
                        .files
                        .values()
                        .any(|file| file.starts_with(&updated))
                });
            if affected {
                schedule(&watcher);
            }
        });
        state.monitors.insert(dir, monitor);
    }
    let result: BTreeMap<_, _> = state
        .files
        .iter()
        .map(|(url, path)| {
            let kind = match path.metadata() {
                Ok(metadata) if metadata.is_dir() => "folder",
                Ok(metadata) if metadata.is_file() => "file",
                _ => "unavailable",
            };
            (url.clone(), kind)
        })
        .collect();
    if state.previous.as_ref() != Some(&result) {
        println!(
            "{}",
            serde_json::to_string(&result).expect("file status is JSON")
        );
        state.previous = Some(result);
    }
}

fn schedule(watcher: &Rc<RefCell<Watcher>>) {
    if watcher.borrow().scheduled {
        return;
    }
    watcher.borrow_mut().scheduled = true;
    let watcher = Rc::clone(watcher);
    glib::idle_add_local_once(move || refresh(&watcher));
}

pub fn run(urls: Vec<String>) -> Result<ExitCode> {
    let files = urls
        .into_iter()
        .filter_map(|raw| {
            let path = url::Url::parse(&raw).ok()?.to_file_path().ok()?;
            Some((raw, path))
        })
        .collect();
    let watcher = Rc::new(RefCell::new(Watcher {
        files,
        monitors: BTreeMap::new(),
        previous: None,
        scheduled: false,
    }));
    let volumes = gio::VolumeMonitor::get();
    for added in [true, false] {
        let watcher = Rc::clone(&watcher);
        let changed = move |_: &gio::VolumeMonitor, _: &gio::Mount| {
            watcher.borrow_mut().monitors.clear();
            schedule(&watcher);
        };
        if added {
            volumes.connect_mount_added(changed);
        } else {
            volumes.connect_mount_removed(changed);
        }
    }
    refresh(&watcher);
    glib::MainLoop::new(None, false).run();
    Ok(ExitCode::SUCCESS)
}
