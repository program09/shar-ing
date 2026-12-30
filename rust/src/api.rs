use std::path::PathBuf;

use crate::frb_generated::StreamSink;
use crate::{SharingEngine, ENGINE_VERSION};

/// Engine runtime status exposed to Flutter.
#[derive(Debug, Clone)]
pub struct EngineStatusDto {
    pub version: String,
    pub running: bool,
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub cert_fingerprint: String,
    pub listen_port: u16,
    pub download_dir: String,
}

/// Discovered LAN peer exposed to Flutter.
#[derive(Debug, Clone)]
pub struct DiscoveredDeviceDto {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub ip_address: String,
    pub port: u16,
    pub fingerprint_preview: String,
}

/// Explicitly paired device exposed to Flutter.
#[derive(Debug, Clone)]
pub struct PairedDeviceDto {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub cert_fingerprint: String,
    pub paired_at_unix: i64,
}

/// Returns the Rust core engine version (fast, non-blocking health check).
#[flutter_rust_bridge::frb(sync)]
pub fn get_engine_version() -> String {
    ENGINE_VERSION.to_string()
}

/// Starts the shar-ing TLS server and mDNS discovery engine.
pub fn start_engine(
    device_name: String,
    platform: String,
    storage_dir: String,
    download_dir: String,
    preferred_port: u16,
) -> Result<EngineStatusDto, String> {
    let engine = SharingEngine::start(
        device_name,
        platform,
        PathBuf::from(storage_dir),
        PathBuf::from(download_dir),
        preferred_port,
    )
    .map_err(|e| e.to_string())?;
    let status = engine.status().map_err(|e| e.to_string())?;
    Ok(EngineStatusDto {
        version: status.version,
        running: status.running,
        device_id: status.device_id,
        device_name: status.device_name,
        platform: status.platform,
        cert_fingerprint: status.cert_fingerprint,
        listen_port: status.listen_port,
        download_dir: status.download_dir,
    })
}

/// Returns the current engine status if started.
pub fn get_engine_status() -> Result<EngineStatusDto, String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    let status = engine.status().map_err(|e| e.to_string())?;
    Ok(EngineStatusDto {
        version: status.version,
        running: status.running,
        device_id: status.device_id,
        device_name: status.device_name,
        platform: status.platform,
        cert_fingerprint: status.cert_fingerprint,
        listen_port: status.listen_port,
        download_dir: status.download_dir,
    })
}

/// Lists all shar-ing devices currently discovered on the local network via mDNS.
pub fn list_discovered_devices() -> Vec<DiscoveredDeviceDto> {
    let Ok(engine) = SharingEngine::current() else {
        return Vec::new();
    };
    engine
        .discovered_devices()
        .into_iter()
        .map(|d| DiscoveredDeviceDto {
            device_id: d.device_id,
            device_name: d.device_name,
            platform: d.platform,
            ip_address: d.ip_address,
            port: d.port,
            fingerprint_preview: d.fingerprint_preview,
        })
        .collect()
}

/// Actively re-announces this device and triggers a fresh mDNS browse query on the LAN.
pub fn refresh_discovery() -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine.refresh_discovery().map_err(|e| e.to_string())
}

/// Lists all explicitly paired devices.
pub fn list_paired_devices() -> Vec<PairedDeviceDto> {
    let Ok(engine) = SharingEngine::current() else {
        return Vec::new();
    };
    engine
        .paired_devices()
        .into_iter()
        .map(|d| PairedDeviceDto {
            device_id: d.device_id,
            device_name: d.device_name,
            platform: d.platform,
            cert_fingerprint: d.cert_fingerprint,
            paired_at_unix: d.paired_at_unix,
        })
        .collect()
}

/// Removes a device from the paired registry.
pub fn unpair_device(device_id: String) -> Result<bool, String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine.unpair_device(&device_id).map_err(|e| e.to_string())
}

/// Updates the visible device name and refreshes mDNS advertisement.
pub fn update_device_name(new_name: String) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine.update_device_name(new_name).map_err(|e| e.to_string())
}

/// Updates the destination folder where incoming photos and videos are saved.
pub fn update_download_dir(path: String) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine
        .update_download_dir(PathBuf::from(path))
        .map_err(|e| e.to_string())
}

/// Enables or disables automatic acceptance of incoming transfers from already-paired devices.
pub fn set_auto_accept_transfers(enabled: bool) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine.set_auto_accept_transfers(enabled);
    Ok(())
}

/// Returns whether automatic acceptance of incoming transfers is currently enabled.
pub fn get_auto_accept_transfers() -> bool {
    SharingEngine::current()
        .map(|e| e.auto_accept_transfers())
        .unwrap_or(false)
}

/// Initiates an explicit pairing request with a discovered peer.
pub fn request_pairing(
    ip: String,
    port: u16,
    peer_device_id: String,
    peer_device_name: String,
    peer_platform: String,
) -> Result<PairedDeviceDto, String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    let paired = engine
        .request_pairing(ip, port, peer_device_id, peer_device_name, peer_platform)
        .map_err(|e| e.to_string())?;
    Ok(PairedDeviceDto {
        device_id: paired.device_id,
        device_name: paired.device_name,
        platform: paired.platform,
        cert_fingerprint: paired.cert_fingerprint,
        paired_at_unix: paired.paired_at_unix,
    })
}

/// Accepts or rejects an incoming pairing request after the user verifies the 6-digit code.
pub fn respond_to_pairing(session_id: String, accept: bool) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine
        .respond_to_pairing(&session_id, accept)
        .map_err(|e| e.to_string())
}

/// Accepts or rejects an incoming photo/video transfer offer.
pub fn respond_to_offer(transfer_id: String, accept: bool) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine
        .respond_to_offer(&transfer_id, accept)
        .map_err(|e| e.to_string())
}

/// Starts sending one or more local photos/videos to a paired peer. Returns the transfer ID.
pub fn start_send_files(
    ip: String,
    port: u16,
    peer_device_id: String,
    file_paths: Vec<String>,
) -> Result<String, String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine
        .start_send_files(ip, port, peer_device_id, file_paths)
        .map_err(|e| e.to_string())
}

/// Requests cancellation of an active send or receive transfer.
pub fn cancel_transfer(transfer_id: String) -> bool {
    let Ok(engine) = SharingEngine::current() else {
        return false;
    };
    engine.cancel_transfer(&transfer_id)
}

/// Starts a screen mirroring client session from macOS to a paired Android peer,
/// streaming JPEG frames directly to Flutter via `frame_sink`.
pub fn start_mirror_session(
    ip: String,
    port: u16,
    peer_device_id: String,
    session_id: String,
    max_width: u32,
    fps: u8,
    quality: u8,
    frame_sink: StreamSink<Vec<u8>>,
) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine
        .start_mirror_client(
            ip,
            port,
            peer_device_id,
            session_id,
            max_width,
            fps,
            quality,
            move |jpeg| frame_sink.add(jpeg).is_ok(),
        )
        .map_err(|e| e.to_string())
}

/// Responds to an incoming screen mirror request on Android after MediaProjection consent.
pub fn respond_to_mirror(
    session_id: String,
    accept: bool,
    width: u32,
    height: u32,
) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    engine
        .respond_to_mirror(&session_id, accept, width, height)
        .map_err(|e| e.to_string())
}

/// Pushes a captured JPEG screen frame from Android into the active TLS mirror stream.
#[flutter_rust_bridge::frb(sync)]
pub fn push_mirror_frame(session_id: String, jpeg_bytes: Vec<u8>) -> bool {
    let Ok(engine) = SharingEngine::current() else {
        return false;
    };
    engine.push_mirror_frame(&session_id, jpeg_bytes)
}

/// Pushes a captured PCM audio chunk from Android into the active TLS mirror stream.
#[flutter_rust_bridge::frb(sync)]
pub fn push_mirror_audio(session_id: String, pcm_bytes: Vec<u8>) -> bool {
    let Ok(engine) = SharingEngine::current() else {
        return false;
    };
    engine.push_mirror_audio(&session_id, pcm_bytes)
}

/// Sends a JSON-encoded RemoteAction (tap, swipe, global_action) from macOS to Android.
pub fn send_remote_input(session_id: String, action_json: String) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    let action: crate::protocol::RemoteAction =
        serde_json::from_str(&action_json).map_err(|e| e.to_string())?;
    engine
        .send_remote_input(&session_id, action)
        .map_err(|e| e.to_string())
}

/// Stops an active screen mirror session on either device.
pub fn stop_mirror_session(session_id: String) {
    if let Ok(engine) = SharingEngine::current() {
        engine.stop_mirror_session(&session_id);
    }
}

/// Streams real-time JSON-encoded EngineEvents (pairing codes, incoming offers, progress, completion)
/// from Rust to Flutter.
pub fn subscribe_engine_events(sink: StreamSink<String>) -> Result<(), String> {
    let engine = SharingEngine::current().map_err(|e| e.to_string())?;
    let mut rx = engine.subscribe_events();
    std::thread::spawn(move || loop {
        match rx.blocking_recv() {
            Ok(event) => {
                if let Ok(json) = serde_json::to_string(&event) {
                    if sink.add(json).is_err() {
                        break;
                    }
                }
            }
            Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
            Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
        }
    });
    Ok(())
}

/// Stops mDNS advertisement and discovery.
pub fn stop_engine() {
    if let Ok(engine) = SharingEngine::current() {
        engine.stop();
    }
}
