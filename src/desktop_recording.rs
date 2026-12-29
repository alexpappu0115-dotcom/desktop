//! desktop session recording (DO-34).
//!
//! On the controlled computer, every remote session started from a controlling
//! computer that belongs to a flagged console user (role default or per-user
//! override) is recorded automatically and uploaded, with a keyboard/mouse
//! activity log, to the recordings service. The local option
//! "allow-auto-record-incoming" cannot switch this off: while a flagged session
//! is active the recorder is created regardless of that option.
//!
//! Settings (Config options, not shown in the client UI):
//!   desktop-recording-url         service base URL (default: check-in host)
//!   desktop-recording-enroll-key  fleet enrollment key, set at install time

use hbb_common::{
    config::Config,
    log,
    sha2::{Digest, Sha256},
};
use scrap::record::RecordState;
use serde_json::json;
use std::{
    collections::HashMap,
    fs::File,
    io::Read,
    path::PathBuf,
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc::{channel, Receiver, Sender},
        Mutex,
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};

#[derive(Clone, Debug)]
struct Peer {
    conn_id: i32,
    peer_id: String,
    peer_name: String,
}

#[derive(Default)]
struct Session {
    active: bool,
    forced: bool,
    started_ms: u64,
    started_iso: String,
    peers: Vec<Peer>,
    events: Vec<(u64, char)>,
    files: Vec<String>,
}

lazy_static::lazy_static! {
    static ref SESSION: Mutex<Session> = Default::default();
    static ref TX: Mutex<Option<Sender<RecordState>>> = Default::default();
    static ref SECRET: Mutex<Option<String>> = Default::default();
}
static UPLOADER_STARTED: AtomicBool = AtomicBool::new(false);
static POLICY_STARTED: AtomicBool = AtomicBool::new(false);

fn now_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as u64).unwrap_or(0)
}

fn iso_now() -> String {
    chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string()
}

fn base_url() -> String {
    let u = Config::get_option("desktop-recording-url");
    if u.trim().is_empty() {
        hbb_common::config::DESKTOP_CHECKIN_API.trim_end_matches('/').to_owned()
    } else {
        u.trim().trim_end_matches('/').to_owned()
    }
}

fn state_dir() -> PathBuf {
    let mut p = Config::path("desktop-recording");
    if !p.exists() {
        std::fs::create_dir_all(&p).ok();
    }
    p
}

fn hmac_sha256_hex(key: &[u8], msg: &[u8]) -> String {
    let mut k = [0u8; 64];
    if key.len() > 64 {
        k[..32].copy_from_slice(&Sha256::digest(key));
    } else {
        k[..key.len()].copy_from_slice(key);
    }
    let mut ipad = [0x36u8; 64];
    let mut opad = [0x5cu8; 64];
    for i in 0..64 {
        ipad[i] ^= k[i];
        opad[i] ^= k[i];
    }
    let inner = Sha256::new().chain_update(ipad).chain_update(msg).finalize();
    let outer = Sha256::new().chain_update(opad).chain_update(inner).finalize();
    hex::encode(outer)
}

fn client() -> Option<reqwest::blocking::Client> {
    reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(60))
        .build()
        .ok()
}

fn enroll() -> Option<String> {
    if let Some(s) = SECRET.lock().unwrap().clone() {
        return Some(s);
    }
    let path = state_dir().join("device-secret");
    if let Ok(s) = std::fs::read_to_string(&path) {
        let s = s.trim().to_owned();
        if !s.is_empty() {
            *SECRET.lock().unwrap() = Some(s.clone());
            return Some(s);
        }
    }
    let key = Config::get_option("desktop-recording-enroll-key");
    if key.trim().is_empty() {
        return None;
    }
    let id = Config::get_id();
    let body = json!({"device_id": id, "enroll_key": key.trim()}).to_string().into_bytes();
    let path = "/api/recording/enroll";
    let resp = signed(client()?.post(format!("{}{}", base_url(), path)), path, "", &body, key.trim().as_bytes())
        .header("Content-Type", "application/json")
        .body(body)
        .send()
        .ok()?;
    let v: serde_json::Value = resp.json().ok()?;
    let s = v.get("secret")?.as_str()?.to_owned();
    let _ = std::fs::write(&path, &s);
    *SECRET.lock().unwrap() = Some(s.clone());
    Some(s)
}

fn sha256_hex(data: &[u8]) -> String {
    hex::encode(Sha256::digest(data))
}

fn nonce_hex() -> String {
    uuid::Uuid::new_v4().simple().to_string()
}

/// Sign method, path, query, device, timestamp, nonce and body hash.
/// Enroll is signed with the fleet enrollment key; later calls use the device secret.
fn signed(req: reqwest::blocking::RequestBuilder, path: &str, query: &str, body: &[u8], secret: &[u8]) -> reqwest::blocking::RequestBuilder {
    let id = Config::get_id();
    let ts = (now_ms() / 1000).to_string();
    let nonce = nonce_hex();
    let msg = format!("v1\nPOST\n{}\n{}\n{}\n{}\n{}\n{}", path, query, id, ts, nonce, sha256_hex(body));
    let sig = hmac_sha256_hex(secret, msg.as_bytes());
    req.header("X-Rec-Device", id)
        .header("X-Rec-Ts", ts)
        .header("X-Rec-Nonce", nonce)
        .header("X-Rec-Auth", sig)
}

/// Ask the service whether any connected controlling computer belongs to a flagged user.
fn fetch_policy(peers: &[String]) -> Option<bool> {
    let secret = enroll()?;
    let path = "/api/recording/policy";
    let body = json!({"peers": peers}).to_string().into_bytes();
    let resp = signed(client()?.post(format!("{}{}", base_url(), path)), path, "", &body, secret.as_bytes())
        .header("Content-Type", "application/json")
        .body(body)
        .send()
        .ok()?;
    let v: serde_json::Value = resp.json().ok()?;
    v.get("record").and_then(|r| r.as_bool())
}

fn policy_loop() {
    loop {
        std::thread::sleep(Duration::from_secs(5));
        let peers: Vec<String> = {
            let s = SESSION.lock().unwrap();
            if !s.active {
                continue;
            }
            s.peers.iter().map(|p| p.peer_id.clone()).collect()
        };
        if peers.is_empty() {
            continue;
        }
        if let Some(rec) = fetch_policy(&peers) {
            let mut s = SESSION.lock().unwrap();
            if rec && !s.forced {
                log::info!("desktop recording: session flagged for recording");
            }
            // Once flagged, stays flagged for the rest of the session.
            s.forced = s.forced || rec;
        }
    }
}

/// Called when a remote (screen) connection is authorized on this computer.
pub fn on_remote_authorized(conn_id: i32, peer_id: String, peer_name: String) {
    if !POLICY_STARTED.swap(true, Ordering::SeqCst) {
        std::thread::spawn(policy_loop);
    }
    let mut s = SESSION.lock().unwrap();
    if !s.active {
        *s = Session::default();
        s.active = true;
        s.started_ms = now_ms();
        s.started_iso = iso_now();
    }
    s.peers.retain(|p| p.conn_id != conn_id);
    s.peers.push(Peer { conn_id, peer_id, peer_name });
    drop(s);
    // Ask right away so recording starts at the beginning of the session.
    std::thread::spawn(|| {
        let peers: Vec<String> = SESSION.lock().unwrap().peers.iter().map(|p| p.peer_id.clone()).collect();
        if let Some(rec) = fetch_policy(&peers) {
            let mut s = SESSION.lock().unwrap();
            s.forced = s.forced || rec;
        }
    });
}

/// Called when a connection ends.
pub fn on_connection_closed(conn_id: i32) {
    let mut s = SESSION.lock().unwrap();
    let before = s.peers.len();
    s.peers.retain(|p| p.conn_id != conn_id);
    if before != s.peers.len() && s.peers.is_empty() {
        s.active = false;
        // forced stays until the recorder finishes and the upload thread reads it.
    }
}

/// True while the current session must be recorded by policy.
pub fn force_incoming() -> bool {
    SESSION.lock().unwrap().forced
}

fn note_input(kind: char) {
    let mut s = SESSION.lock().unwrap();
    if s.active && s.forced {
        let t = now_ms().saturating_sub(s.started_ms);
        // Coalesce bursts: keep at most one event per 250 ms.
        if let Some((last, _)) = s.events.last() {
            if t.saturating_sub(*last) < 250 {
                return;
            }
        }
        s.events.push((t, kind));
    }
}

pub fn note_mouse() {
    note_input('m');
}

pub fn note_key() {
    note_input('k');
}

pub fn recorder_channel() -> Sender<RecordState> {
    let mut tx = TX.lock().unwrap();
    if let Some(t) = tx.as_ref() {
        return t.clone();
    }
    let (t, rx) = channel();
    *tx = Some(t.clone());
    if !UPLOADER_STARTED.swap(true, Ordering::SeqCst) {
        std::thread::spawn(move || upload_loop(rx));
        // Resume uploads left in the retry folder by an earlier run.
        if state_dir().join("pending").exists() {
            start_retry_thread();
        }
    }
    t
}

fn post(secret: &str, query: &[(&str, &str)], body: Vec<u8>) -> Result<serde_json::Value, String> {
    let path = "/api/recording/upload";
    let c = client().ok_or("client")?;
    let qs = query.iter().map(|(k, v)| format!("{}={}", k, v)).collect::<Vec<_>>().join("&");
    let url = if qs.is_empty() { format!("{}{}", base_url(), path) } else { format!("{}{}?{}", base_url(), path, qs) };
    let resp = signed(c.post(url), path, &qs, &body, secret.as_bytes())
        .body(body)
        .send()
        .map_err(|e| e.to_string())?;
    if !resp.status().is_success() {
        return Err(format!("status {}", resp.status()));
    }
    resp.json::<serde_json::Value>().map_err(|e| e.to_string())
}

struct Pending {
    path: String,
    name: String,
    forced: bool,
    local_keep: bool,
    started_iso: String,
    peers: Vec<Peer>,
    events: Vec<(u64, char)>,
}

fn upload_loop(rx: Receiver<RecordState>) {
    let mut files: HashMap<String, Pending> = HashMap::new();
    let mut current = String::new();
    while let Ok(state) = rx.recv() {
        match state {
            RecordState::NewFile(p) => {
                let name = PathBuf::from(&p).file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
                let s = SESSION.lock().unwrap();
                let local_keep = hbb_common::config::option2bool(
                    "allow-auto-record-incoming",
                    &Config::get_option("allow-auto-record-incoming"),
                );
                files.insert(name.clone(), Pending {
                    path: p,
                    name: name.clone(),
                    forced: s.forced,
                    local_keep,
                    started_iso: if s.started_iso.is_empty() { iso_now() } else { s.started_iso.clone() },
                    peers: s.peers.clone(),
                    events: vec![],
                });
                current = name;
            }
            RecordState::NewFrame => {
                if let Some(f) = files.get_mut(&current) {
                    if !f.forced && SESSION.lock().unwrap().forced {
                        f.forced = true;
                    }
                }
            }
            RecordState::WriteTail | RecordState::RemoveFile => {
                let removed = matches!(state, RecordState::RemoveFile);
                // The recorder for this file is finished. Find it: the most recent file.
                let name = current.clone();
                if let Some(mut f) = files.remove(&name) {
                    if removed {
                        continue;
                    }
                    let s = SESSION.lock().unwrap();
                    f.forced = f.forced || s.forced;
                    f.events = s.events.clone();
                    if !s.peers.is_empty() {
                        f.peers = s.peers.clone();
                    }
                    drop(s);
                    std::thread::spawn(move || finish(f));
                }
            }
        }
    }
}

fn finish(f: Pending) {
    if !f.forced {
        if !f.local_keep {
            std::fs::remove_file(&f.path).ok();
        }
        return;
    }
    let secret = match enroll() {
        Some(s) => s,
        None => {
            log::warn!("desktop recording: not enrolled, keeping {} for retry", f.name);
            queue_retry(&f);
            return;
        }
    };
    if let Err(e) = upload_all(&secret, &f) {
        log::warn!("desktop recording: upload of {} failed: {}, will retry", f.name, e);
        queue_retry(&f);
        return;
    }
    // Server holds the complete file: remove the local copy.
    std::fs::remove_file(&f.path).ok();
    log::info!("desktop recording: uploaded {}", f.name);
}

fn upload_all(secret: &str, f: &Pending) -> Result<(), String> {
    post(secret, &[("file", &f.name), ("type", "new")], vec![])?;
    let mut file = File::open(&f.path).map_err(|e| e.to_string())?;
    let len = file.metadata().map_err(|e| e.to_string())?.len();
    let mut off = 0u64;
    let mut buf = vec![0u8; 1024 * 1024];
    while off < len {
        let n = file.read(&mut buf).map_err(|e| e.to_string())?;
        if n == 0 {
            break;
        }
        post(secret, &[("file", &f.name), ("type", "part"), ("offset", &off.to_string()), ("length", &n.to_string())], buf[..n].to_vec())?;
        off += n as u64;
    }
    let mut log = String::new();
    for (t, k) in &f.events {
        log.push_str(&format!("{{\"t\":{},\"k\":\"{}\"}}\n", t, k));
    }
    post(secret, &[("file", &f.name), ("type", "input")], log.into_bytes())?;
    let peers: Vec<_> = f.peers.iter().map(|p| json!({"conn_id": p.conn_id, "peer_id": p.peer_id, "peer_name": p.peer_name})).collect();
    let meta = json!({"started_at": f.started_iso, "ended_at": iso_now(), "peers": peers});
    post(secret, &[("file", &f.name), ("type", "meta")], meta.to_string().into_bytes())?;
    post(secret, &[("file", &f.name), ("type", "done")], vec![])?;
    let st = post(secret, &[("file", &f.name), ("type", "status")], vec![])?;
    if st.get("received").and_then(|v| v.as_bool()) != Some(true) {
        return Err("server did not confirm receipt".into());
    }
    Ok(())
}

fn queue_retry(f: &Pending) {
    let dir = state_dir().join("pending");
    std::fs::create_dir_all(&dir).ok();
    let dst = dir.join(&f.name);
    if std::fs::rename(&f.path, &dst).is_err() {
        let _ = std::fs::copy(&f.path, &dst);
    }
    let mut log = String::new();
    for (t, k) in &f.events {
        log.push_str(&format!("{{\"t\":{},\"k\":\"{}\"}}\n", t, k));
    }
    let _ = std::fs::write(dir.join(format!("{}.input", f.name)), log);
    let peers: Vec<_> = f.peers.iter().map(|p| json!({"conn_id": p.conn_id, "peer_id": p.peer_id, "peer_name": p.peer_name})).collect();
    let _ = std::fs::write(dir.join(format!("{}.meta", f.name)), json!({"started_at": f.started_iso, "ended_at": iso_now(), "peers": peers}).to_string());
    start_retry_thread();
}

static RETRY_STARTED: AtomicBool = AtomicBool::new(false);

fn start_retry_thread() {
    if RETRY_STARTED.swap(true, Ordering::SeqCst) {
        return;
    }
    std::thread::spawn(|| loop {
        std::thread::sleep(Duration::from_secs(120));
        let dir = state_dir().join("pending");
        let secret = match enroll() {
            Some(s) => s,
            None => continue,
        };
        let entries = match std::fs::read_dir(&dir) {
            Ok(e) => e,
            Err(_) => continue,
        };
        for e in entries.flatten() {
            let p = e.path();
            let name = p.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
            if name.ends_with(".input") || name.ends_with(".meta") {
                continue;
            }
            let events = std::fs::read_to_string(dir.join(format!("{}.input", name))).unwrap_or_default()
                .lines()
                .filter_map(|l| serde_json::from_str::<serde_json::Value>(l).ok())
                .filter_map(|v| Some((v.get("t")?.as_u64()?, v.get("k")?.as_str()?.chars().next()?)))
                .collect();
            let meta: serde_json::Value = std::fs::read_to_string(dir.join(format!("{}.meta", name))).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or(json!({}));
            let peers = meta.get("peers").and_then(|p| p.as_array()).map(|a| a.iter().map(|p| Peer {
                conn_id: p.get("conn_id").and_then(|v| v.as_i64()).unwrap_or(0) as i32,
                peer_id: p.get("peer_id").and_then(|v| v.as_str()).unwrap_or("").to_owned(),
                peer_name: p.get("peer_name").and_then(|v| v.as_str()).unwrap_or("").to_owned(),
            }).collect()).unwrap_or_default();
            let f = Pending {
                path: p.to_string_lossy().to_string(),
                name: name.clone(),
                forced: true,
                local_keep: false,
                started_iso: meta.get("started_at").and_then(|v| v.as_str()).unwrap_or("").to_owned(),
                peers,
                events,
            };
            if upload_all(&secret, &f).is_ok() {
                std::fs::remove_file(&p).ok();
                std::fs::remove_file(dir.join(format!("{}.input", name))).ok();
                std::fs::remove_file(dir.join(format!("{}.meta", name))).ok();
            }
        }
    });
}
