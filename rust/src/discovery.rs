use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::{Arc, RwLock};

use mdns_sd::{ServiceDaemon, ServiceEvent, ServiceInfo};
use serde::{Deserialize, Serialize};

use crate::error::{SharingError, SharingResult};
use crate::protocol::MDNS_SERVICE_TYPE;

/// A shar-ing device discovered on the local network via mDNS/DNS-SD.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiscoveredDevice {
    pub device_id: String,
    pub device_name: String,
    pub platform: String,
    pub ip_address: String,
    pub port: u16,
    pub fingerprint_preview: String,
    pub fullname: String,
}

/// Manages mDNS service advertisement and browsing on the LAN.
pub struct DiscoveryManager {
    daemon: ServiceDaemon,
    local_device_id: String,
    registered_fullname: RwLock<Option<String>>,
    devices: Arc<RwLock<HashMap<String, DiscoveredDevice>>>,
    fullname_to_id: Arc<RwLock<HashMap<String, String>>>,
}

impl DiscoveryManager {
    pub fn new(local_device_id: String) -> SharingResult<Self> {
        let daemon = ServiceDaemon::new()
            .map_err(|e| SharingError::Discovery(format!("Failed to start mDNS daemon: {e}")))?;
        Ok(Self {
            daemon,
            local_device_id,
            registered_fullname: RwLock::new(None),
            devices: Arc::new(RwLock::new(HashMap::new())),
            fullname_to_id: Arc::new(RwLock::new(HashMap::new())),
        })
    }

    /// Publishes this device as a `_sharing._tcp.local.` service on the local network.
    pub fn start_advertising(
        &self,
        device_name: &str,
        platform: &str,
        cert_fingerprint: &str,
        port: u16,
    ) -> SharingResult<()> {
        let short_id: String = self
            .local_device_id
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .take(12)
            .collect();
        let instance_name = format!("sharing-{short_id}");
        let host_name = format!("{instance_name}.local.");
        let fp_preview: String = cert_fingerprint.chars().take(16).collect();

        let mut properties = HashMap::new();
        properties.insert("device_id".to_string(), self.local_device_id.clone());
        properties.insert("device_name".to_string(), device_name.to_string());
        properties.insert("platform".to_string(), platform.to_string());
        properties.insert("fp".to_string(), fp_preview);
        properties.insert("v".to_string(), "1".to_string());

        let service_info = ServiceInfo::new(
            MDNS_SERVICE_TYPE,
            &instance_name,
            &host_name,
            "",
            port,
            Some(properties),
        )
        .map_err(|e| SharingError::Discovery(format!("Invalid mDNS service info: {e}")))?
        .enable_addr_auto();

        let fullname = service_info.get_fullname().to_string();
        self.daemon
            .register(service_info)
            .map_err(|e| SharingError::Discovery(format!("Failed to register mDNS service: {e}")))?;

        if let Ok(mut slot) = self.registered_fullname.write() {
            *slot = Some(fullname);
        }
        Ok(())
    }

    /// Starts browsing for nearby shar-ing devices in a background thread.
    pub fn start_browsing(&self) -> SharingResult<()> {
        let receiver = self
            .daemon
            .browse(MDNS_SERVICE_TYPE)
            .map_err(|e| SharingError::Discovery(format!("Failed to browse mDNS: {e}")))?;

        let devices = self.devices.clone();
        let fullname_to_id = self.fullname_to_id.clone();
        let local_id = self.local_device_id.clone();

        std::thread::spawn(move || {
            while let Ok(event) = receiver.recv() {
                match event {
                    ServiceEvent::ServiceResolved(info) => {
                        let props = info.get_properties();
                        let device_id = props
                            .get_property_val_str("device_id")
                            .unwrap_or_default()
                            .to_string();
                        if device_id.is_empty() || device_id == local_id {
                            continue;
                        }
                        let device_name = props
                            .get_property_val_str("device_name")
                            .unwrap_or("SHAR-ING Device")
                            .to_string();
                        let platform = props
                            .get_property_val_str("platform")
                            .unwrap_or("unknown")
                            .to_string();
                        let fp_preview = props
                            .get_property_val_str("fp")
                            .unwrap_or("")
                            .to_string();

                        // Prefer IPv4 address for broadest Android <-> macOS LAN compatibility.
                        let chosen_ip = info
                            .get_addresses()
                            .iter()
                            .find(|ip| matches!(ip, IpAddr::V4(_)))
                            .or_else(|| info.get_addresses().iter().next())
                            .map(|ip| ip.to_string());

                        let Some(ip_address) = chosen_ip else {
                            continue;
                        };

                        let fullname = info.get_fullname().to_string();
                        let entry = DiscoveredDevice {
                            device_id: device_id.clone(),
                            device_name,
                            platform,
                            ip_address,
                            port: info.get_port(),
                            fingerprint_preview: fp_preview,
                            fullname: fullname.clone(),
                        };

                        if let Ok(mut map) = devices.write() {
                            map.insert(device_id.clone(), entry);
                        }
                        if let Ok(mut f2i) = fullname_to_id.write() {
                            f2i.insert(fullname, device_id);
                        }
                    }
                    ServiceEvent::ServiceRemoved(_ty, fullname) => {
                        let removed_id = fullname_to_id
                            .write()
                            .ok()
                            .and_then(|mut f2i| f2i.remove(&fullname));
                        if let Some(id) = removed_id {
                            if let Ok(mut map) = devices.write() {
                                map.remove(&id);
                            }
                        }
                    }
                    _ => {}
                }
            }
        });

        Ok(())
    }

    /// Re-announces this device and triggers a fresh mDNS browse query on the LAN.
    pub fn refresh(
        &self,
        device_name: &str,
        platform: &str,
        cert_fingerprint: &str,
        port: u16,
    ) -> SharingResult<()> {
        let _ = self.daemon.stop_browse(MDNS_SERVICE_TYPE);
        self.start_advertising(device_name, platform, cert_fingerprint, port)?;
        self.start_browsing()?;
        Ok(())
    }

    pub fn list_devices(&self) -> Vec<DiscoveredDevice> {
        self.devices
            .read()
            .map(|m| m.values().cloned().collect())
            .unwrap_or_default()
    }

    pub fn stop(&self) {
        if let Ok(mut slot) = self.registered_fullname.write() {
            if let Some(fullname) = slot.take() {
                let _ = self.daemon.unregister(&fullname);
            }
        }
        let _ = self.daemon.stop_browse(MDNS_SERVICE_TYPE);
        let _ = self.daemon.shutdown();
    }
}

impl Drop for DiscoveryManager {
    fn drop(&mut self) {
        self.stop();
    }
}
