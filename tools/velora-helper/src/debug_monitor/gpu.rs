//! Collect per-device readings from DRM sysfs and the NVIDIA driver for the debug monitor. Missing
//! measurements stay optional.

use futures_util::{stream::FuturesUnordered, StreamExt};
use serde_json::{json, Value};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs, io,
    path::{Path, PathBuf},
    process::Stdio,
    time::Duration,
};

fn number(path: &Path) -> Option<f64> {
    fs::read_to_string(path)
        .ok()?
        .trim()
        .parse::<f64>()
        .ok()
        .filter(|n| n.is_finite() && *n >= 0.0)
}

// NVIDIA's proprietary driver exports these counters through NVML instead of DRM sysfs.
// Bound the query and terminate it when the monitor stops, even if the driver is unresponsive.
async fn nvidia(device: &Path) -> Option<Vec<Option<f64>>> {
    let pci = fs::canonicalize(device).ok()?;
    let mut command = tokio::process::Command::new("nvidia-smi");
    command
        .arg("-i")
        .arg(pci.file_name()?)
        .args([
            "--query-gpu=utilization.gpu,power.draw,memory.used,memory.total",
            "--format=csv,noheader,nounits",
        ])
        .env("LC_ALL", "C")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    let output = tokio::time::timeout(Duration::from_millis(900), command.output())
        .await
        .ok()?
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let values: Vec<_> = std::str::from_utf8(&output.stdout)
        .ok()?
        .lines()
        .next()?
        .split(',')
        .map(|s| {
            s.trim()
                .parse::<f64>()
                .ok()
                .filter(|n| n.is_finite() && *n >= 0.0)
        })
        .collect();
    (values.len() == 4).then_some(values)
}

fn sysfs_reading(path: &Path, id: &str) -> (Value, Option<PathBuf>) {
    let device = path.join("device");
    let driver = fs::read_link(device.join("driver")).ok();
    let driver = driver
        .as_deref()
        .and_then(Path::file_name)
        .and_then(|s| s.to_str())
        .unwrap_or("");
    let label = match driver {
        "i915" | "xe" => "Intel",
        "amdgpu" | "radeon" => "AMD",
        "nvidia" | "nouveau" => "NVIDIA",
        other => other,
    };
    let name = if label.is_empty() {
        id.into()
    } else {
        format!("{label} {id}")
    };
    let power = fs::read_to_string(device.join("power/runtime_status")).unwrap_or_default();
    if matches!(power.trim(), "suspended" | "suspending") {
        return (json!({"name":name,"asleep":true}), None);
    }

    let busy = number(&device.join("gpu_busy_percent"));
    let watts = fs::read_dir(device.join("hwmon"))
        .into_iter()
        .flatten()
        .flatten()
        .find_map(|hw| {
            number(&hw.path().join("power1_input"))
                .or_else(|| number(&hw.path().join("power1_average")))
                .map(|uw| uw / 1e6)
        });
    let used = number(&device.join("mem_info_vram_used")).map(|b| b / 1048576.0);
    let total = number(&device.join("mem_info_vram_total")).map(|b| b / 1048576.0);
    // Intel also exposes a live clock on systems without a readable utilization counter.
    let clock = if matches!(driver, "i915" | "xe") {
        [
            "gt/gt0/rps_act_freq_mhz",
            "gt_act_freq_mhz",
            "device/tile0/gt0/freq0/act_freq",
        ]
        .iter()
        .find_map(|attr| number(&path.join(attr)))
    } else {
        None
    };
    (
        json!({"name":name,"busy":busy.filter(|v| *v <= 100.0),"mhz":clock,
           "watts":watts,"vram_used_mib":used,"vram_total_mib":total}),
        (driver == "nvidia").then_some(device),
    )
}

pub(super) async fn reading(path: PathBuf, index: u32) -> io::Result<Value> {
    let (mut row, device) =
        tokio::task::spawn_blocking(move || sysfs_reading(&path, &format!("card{index}"))).await?;
    if let Some(device) = device {
        if let Some(values) = nvidia(&device).await {
            for (key, value) in ["busy", "watts", "vram_used_mib", "vram_total_mib"]
                .into_iter()
                .zip(values)
            {
                if let Some(value) = value.filter(|v| key != "busy" || *v <= 100.0) {
                    row[key] = json!(value);
                }
            }
        }
    }
    Ok(row)
}

pub(super) fn devices(drm: &Path) -> BTreeMap<u32, PathBuf> {
    fs::read_dir(drm)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|entry| {
            let index = entry
                .file_name()
                .to_str()?
                .strip_prefix("card")?
                .parse()
                .ok()?;
            Some((index, entry.path()))
        })
        .collect()
}

pub(super) async fn monitor(
    drm: &Path,
    mut publish: impl FnMut(Vec<&Value>) -> io::Result<()>,
) -> io::Result<()> {
    let mut timer = super::interval(500);
    let mut known = BTreeMap::new();
    let mut in_flight = BTreeSet::new();
    let mut pending = FuturesUnordered::new();
    let mut readings = BTreeMap::new();
    loop {
        tokio::select! {
            _ = timer.tick() => {
                known = devices(drm);
                let count = readings.len();
                readings.retain(|id, _| known.contains_key(id));
                if readings.len() != count { publish(readings.values().collect())?; }
                for (&id, path) in &known {
                    if in_flight.insert(id) {
                        let path = path.clone();
                        pending.push(async move { (id, reading(path, id).await) });
                    }
                }
            }
            Some((id, row)) = pending.next(), if !pending.is_empty() => {
                in_flight.remove(&id);
                let row = row?;
                if known.contains_key(&id) && readings.get(&id) != Some(&row) {
                    readings.insert(id, row);
                    publish(readings.values().collect())?;
                }
            }
        }
    }
}
