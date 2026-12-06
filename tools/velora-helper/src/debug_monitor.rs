//! One in-memory sampler shared by the shell HUD and the Debug Mode settings page.
mod gpu;

use crate::{power, processes, subprocess};
use anyhow::Result;
use serde_json::{json, Value};
use std::cell::RefCell;
use std::collections::HashMap;
use std::io::{self, Write};
use std::path::Path;
use std::time::{Duration, Instant};
use std::{fs, process::ExitCode};

struct Cpu {
    total: u64,
    idle: u64,
}

impl Cpu {
    fn read(stat: &str) -> Option<Self> {
        let mut fields = stat.lines().next()?.split_whitespace();
        if fields.next()? != "cpu" {
            return None;
        }
        // Guest time is already counted in user and nice.
        let ticks: Vec<u64> = fields
            .take(8)
            .map(str::parse)
            .collect::<Result<_, _>>()
            .ok()?;
        Some(Self {
            total: ticks.iter().sum(),
            idle: ticks.get(3)? + ticks.get(4)?,
        })
    }

    fn usage(&self, before: &Self) -> Option<f64> {
        let total = self.total.checked_sub(before.total)?;
        let idle = self.idle.checked_sub(before.idle)?;
        (total > 0).then(|| 100.0 * total.saturating_sub(idle) as f64 / total as f64)
    }
}

fn memory(info: &str) -> Option<Value> {
    let kib = |key| {
        info.lines()
            .find_map(|line| line.strip_prefix(key))?
            .split_whitespace()
            .next()?
            .parse::<u64>()
            .ok()
    };
    let total = kib("MemTotal:")?;
    let used = total.checked_sub(kib("MemAvailable:")?)?;
    (total > 0).then(|| json!({"used_kib":used, "total_kib":total}))
}

fn shell_file(path: &Path, shell: &Path) -> bool {
    path.starts_with(shell) || path.ancestors().any(|dir| dir.ends_with("quickshell/ii"))
}

// Inspect argv only for interpreters and our multipurpose helper. Never publish command lines.
fn process_name(dir: &Path, shell: &Path) -> Option<String> {
    let exe = fs::read_link(dir.join("exe")).ok()?;
    let name = exe.file_name()?.to_str()?.trim_end_matches(" (deleted)");
    if name.starts_with("velora-") && name != "velora-helper" {
        return Some(name.to_string());
    }
    let quickshell = matches!(name, "quickshell" | "qs");
    if !quickshell
        && name != "velora-helper"
        && !name.starts_with("python")
        && !matches!(name, "sh" | "dash" | "bash" | "zsh")
    {
        return None;
    }
    let raw = fs::read(dir.join("cmdline")).ok()?;
    let args: Vec<_> = raw
        .split(|b| *b == 0)
        .skip(1)
        .filter(|s| !s.is_empty())
        .map(String::from_utf8_lossy)
        .collect();
    if name == "velora-helper" {
        let verb = args
            .first()
            .filter(|v| v.len() <= 32 && v.bytes().all(|b| b.is_ascii_lowercase() || b == b'-'));
        return Some(verb.map_or_else(|| name.into(), |v| format!("{name} · {v}")));
    }
    let absolute = |arg: &str| {
        let path = Path::new(arg);
        if path.is_absolute() {
            Some(path.to_owned())
        } else {
            Some(fs::read_link(dir.join("cwd")).ok()?.join(path))
        }
    };
    if quickshell {
        for pair in args.windows(2) {
            match pair[0].as_ref() {
                "-c" | "--config" if pair[1] == "ii" => return Some("qs · ii".into()),
                "-p" | "--path" => {
                    let path = absolute(&pair[1])?;
                    if shell_file(&path, shell) {
                        return Some(format!("qs · {}", path.file_stem()?.to_string_lossy()));
                    }
                }
                _ => {}
            }
        }
        return None;
    }
    let script = absolute(args.iter().find(|arg| !arg.starts_with('-'))?)?;
    shell_file(&script, shell).then(|| {
        script
            .file_name()
            .unwrap_or_default()
            .to_string_lossy()
            .into()
    })
}

struct Task {
    pid: u32,
    start: u64,
    name: String,
    ticks: u64,
    rss_kib: Option<u64>,
}

impl Task {
    fn read(pid: u32, dir: &Path, shell: &Path, page_kib: u64) -> Option<Self> {
        let name = process_name(dir, shell)?;
        let stat = fs::read_to_string(dir.join("stat")).ok()?;
        let mut fields = stat.rsplit_once(')')?.1.split_whitespace();
        let start = fields.nth(19)?.parse().ok()?;
        let rss_kib = fields.nth(1)?.parse::<u64>().ok()?.checked_mul(page_kib);
        Some(Self {
            pid,
            start,
            name,
            ticks: processes::cpu_ticks(&stat)?,
            rss_kib,
        })
    }
}

#[derive(Default)]
struct ProcessUsage {
    tasks: HashMap<(u32, u64), (Instant, u64)>,
}

fn system_sample(proc: &Path, previous: &mut Option<(Instant, Cpu)>) -> Value {
    let now = Instant::now();
    let cpu = fs::read_to_string(proc.join("stat"))
        .ok()
        .and_then(|s| Cpu::read(&s));
    let usage = cpu.as_ref().and_then(|cpu| {
        let (at, before) = previous.as_ref()?;
        (now.duration_since(*at) < Duration::from_secs(10)).then(|| cpu.usage(before))?
    });
    *previous = cpu.map(|cpu| (now, cpu));
    let mem = fs::read_to_string(proc.join("meminfo"))
        .ok()
        .and_then(|s| memory(&s));
    json!({"cpu": usage, "memory": mem})
}

fn seconds_between(before: Instant, now: Instant) -> Option<f64> {
    let seconds = now.duration_since(before).as_secs_f64();
    (seconds > 0.0 && seconds < 10.0).then_some(seconds)
}

fn power_sample(sys: &Path, previous: &mut Option<(Instant, power::PackageEnergy)>) -> Value {
    let packages = power::package_energy(&sys.join("class/powercap"));
    let now = Instant::now();
    let watts = previous
        .as_ref()
        .and_then(|(at, old)| power::package_watts(old, &packages, seconds_between(*at, now)?));
    *previous = Some((now, packages));
    json!({"battery_w":power::battery_watts(&sys.join("class/power_supply")), "package_w":watts})
}

impl ProcessUsage {
    fn sample(&mut self, proc: &Path, shell: &Path, hz: f64, page_kib: u64) -> Value {
        let previous = std::mem::take(&mut self.tasks);
        let mut rows = Vec::new();
        for (pid, dir) in processes::my_processes(proc, rustix::process::getuid().as_raw()) {
            let Some(task) = Task::read(pid, &dir, shell, page_kib) else {
                continue;
            };
            let id = (task.pid, task.start);
            let now = Instant::now();
            let cpu = previous.get(&id).and_then(|(at, ticks)| {
                let seconds = seconds_between(*at, now)?;
                Some(100.0 * task.ticks.checked_sub(*ticks)? as f64 / (hz * seconds))
            });
            self.tasks.insert(id, (now, task.ticks));
            rows.push((cpu, task));
        }
        rows.sort_by(|(a, x), (b, y)| {
            b.unwrap_or(-1.0)
                .total_cmp(&a.unwrap_or(-1.0))
                .then(y.rss_kib.cmp(&x.rss_kib))
                .then(x.pid.cmp(&y.pid))
        });
        let processes: Vec<_> = rows
            .into_iter()
            .map(|(cpu, t)| {
                json!({
                    "pid":t.pid, "name":t.name, "cpu":cpu, "rss_kib":t.rss_kib
                })
            })
            .collect();
        json!({"processes":processes})
    }
}

fn interval(ms: u64) -> tokio::time::Interval {
    let mut timer = tokio::time::interval(Duration::from_millis(ms));
    timer.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    timer
}

// Keep blocking kernel reads off the async dispatcher. Each source owns its
// previous counters and starts at most one read at a time.
async fn sample_every(
    ms: u64,
    mut read: impl FnMut() -> Value + Send + 'static,
    publish: impl Fn(Value) -> io::Result<()>,
) -> io::Result<()> {
    let mut timer = interval(ms);
    loop {
        timer.tick().await;
        let (reader, value) = tokio::task::spawn_blocking(move || {
            let value = read();
            (read, value)
        })
        .await?;
        read = reader;
        publish(value)?;
    }
}

// Each line remains a complete snapshot for existing readers. Independent sources
// publish as soon as a reading is ready, including while a GPU driver is busy.
async fn stream(shell: std::path::PathBuf, hz: f64, page_kib: u64) -> io::Result<()> {
    let snapshot = RefCell::new(json!({"cpu":null, "memory":null, "battery_w":null,
                                      "package_w":null, "processes":[], "gpus":[]}));
    let publish = |update: Value| {
        let mut snapshot = snapshot.borrow_mut();
        if let Value::Object(fields) = update {
            snapshot.as_object_mut().unwrap().extend(fields);
        }
        writeln!(io::stdout().lock(), "{snapshot}")
    };
    let mut cpu = None;
    let system = sample_every(
        100,
        move || system_sample(Path::new("/proc"), &mut cpu),
        publish,
    );
    let mut energy = None;
    let power = sample_every(
        500,
        move || power_sample(Path::new("/sys"), &mut energy),
        publish,
    );
    let mut tasks = ProcessUsage::default();
    let processes = sample_every(
        500,
        move || tasks.sample(Path::new("/proc"), &shell, hz, page_kib),
        publish,
    );
    let gpus = gpu::monitor(Path::new("/sys/class/drm"), |cards| {
        publish(json!({"gpus":cards}))
    });
    tokio::try_join!(system, power, processes, gpus)?;
    Ok(())
}

pub fn run() -> Result<ExitCode> {
    let shell = crate::shell_dir();
    // Both constants are positive on Linux, and depend on the kernel/architecture.
    let hz = unsafe { libc::sysconf(libc::_SC_CLK_TCK) };
    let page_size = unsafe { libc::sysconf(libc::_SC_PAGESIZE) };
    anyhow::ensure!(
        hz > 0 && page_size >= 1024,
        "could not read kernel clock tick or page size"
    );
    subprocess::interruptible(
        async {
            match stream(shell, hz as f64, page_size as u64 / 1024).await {
                Ok(()) => Ok(ExitCode::SUCCESS),
                Err(e) if e.kind() == io::ErrorKind::BrokenPipe => Ok(ExitCode::SUCCESS),
                Err(e) => Err(e.into()),
            }
        },
        || {},
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;
    use tempfile::tempdir;

    fn stat(pid: u32, ticks: u64, start: u64) -> String {
        let mut fields = vec!["0".to_string(); 22];
        fields[0] = "S".into();
        fields[11] = ticks.to_string();
        fields[19] = start.to_string();
        fields[21] = "8".into();
        format!("{pid} (window (monitor)) {}", fields.join(" "))
    }

    #[test]
    fn measures_deltas_filters_shells_and_detects_reused_pids() {
        let tmp = tempdir().unwrap();
        let proc = tmp.path();
        let shell = Path::new("/usr/share/velora/dots/.config/quickshell/ii");
        for (pid, exe, args) in [
            (10, "quickshell", &b"qs\0-n\0-c\0ii\0"[..]),
            (
                11,
                "quickshell",
                b"qs\0-p\0/home/u/.config/quickshell/ii/settings.qml\0",
            ),
            (12, "quickshell", b"qs\0-c\0other\0"),
            (
                13,
                "python3",
                b"python\0-B\0/home/u/.config/quickshell/ii/scripts/shell-session\0ii\0",
            ),
            (14, "bash", b"sh\0-c\0echo velora-helper\0"),
            (15, "velora-connectivityd", b"velora-connectivityd\0"),
        ] {
            let dir = proc.join(pid.to_string());
            fs::create_dir(&dir).unwrap();
            symlink(format!("/usr/bin/{exe}"), dir.join("exe")).unwrap();
            fs::write(dir.join("cmdline"), args).unwrap();
            fs::write(dir.join("stat"), stat(pid, 0, 100)).unwrap();
        }
        fs::write(proc.join("stat"), "cpu 100 0 0 400 20 0 0 0 12 0").unwrap();
        fs::write(
            proc.join("meminfo"),
            "MemTotal: 1024 kB\nMemAvailable: 600 kB",
        )
        .unwrap();
        let mut state = ProcessUsage::default();
        let mut cpu = None;
        let first_system = system_sample(proc, &mut cpu);
        let first = state.sample(proc, shell, 100.0, 4);
        let power = power_sample(proc, &mut None);
        assert!(
            first_system["cpu"].is_null()
                && power["battery_w"].is_null()
                && power["package_w"].is_null()
        );
        assert_eq!(first_system["memory"]["used_kib"], 424);
        let names: Vec<_> = first["processes"]
            .as_array()
            .unwrap()
            .iter()
            .map(|p| p["name"].as_str().unwrap())
            .collect();
        assert_eq!(
            names,
            [
                "qs · ii",
                "qs · settings",
                "shell-session",
                "velora-connectivityd"
            ]
        );
        fs::write(proc.join("10/stat"), stat(10, 100, 100)).unwrap();
        fs::write(proc.join("11/stat"), stat(11, 999, 101)).unwrap();
        fs::write(proc.join("stat"), "cpu 125 0 0 450 45 0 0 0 25 0").unwrap();
        for (at, _) in state.tasks.values_mut() {
            *at = Instant::now() - Duration::from_secs(2);
        }
        let next = state.sample(proc, shell, 100.0, 4);
        assert_eq!(system_sample(proc, &mut cpu)["cpu"], 25.0);
        let top = &next["processes"][0];
        assert_eq!(top["pid"], 10);
        assert_eq!(top["rss_kib"], 32);
        assert!((top["cpu"].as_f64().unwrap() - 50.0).abs() < 1.0);
        assert!(next["processes"]
            .as_array()
            .unwrap()
            .iter()
            .find(|p| p["pid"] == 11)
            .unwrap()["cpu"]
            .is_null());
    }

    #[tokio::test]
    async fn drm_cards_report_measured_values_sleep_and_missing_sensors() {
        let tmp = tempdir().unwrap();
        let drm = tmp.path();
        for name in ["card0", "card0-HDMI-A-1", "card1", "card2", "renderD128"] {
            fs::create_dir_all(drm.join(name).join("device/power")).unwrap();
        }
        let amd = drm.join("card0/device");
        symlink("/drivers/amdgpu", amd.join("driver")).unwrap();
        fs::write(amd.join("gpu_busy_percent"), "42").unwrap();
        fs::write(amd.join("mem_info_vram_used"), "3145728").unwrap();
        fs::create_dir_all(amd.join("hwmon/hwmon0")).unwrap();
        fs::write(amd.join("hwmon/hwmon0/power1_average"), "6000000").unwrap();
        let asleep = drm.join("card1/device");
        symlink("/drivers/nvidia", asleep.join("driver")).unwrap();
        fs::write(asleep.join("power/runtime_status"), "suspended").unwrap();
        let mut cards = Vec::new();
        for (index, path) in gpu::devices(drm) {
            cards.push(gpu::reading(path, index).await.unwrap());
        }
        assert_eq!(cards.len(), 3);
        assert_eq!(cards[0]["busy"], 42.0);
        assert_eq!(cards[0]["watts"], 6.0);
        assert_eq!(cards[0]["vram_used_mib"], 3.0);
        assert_eq!(cards[1], json!({"name":"NVIDIA card1","asleep":true}));
        assert!(cards[2]["busy"].is_null() && cards[2]["watts"].is_null());
    }
}
