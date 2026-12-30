use std::net::SocketAddr;
use std::sync::Arc;

use shar_ing_core::error::SharingError;
use shar_ing_core::protocol::{MediaKind, MediaMetadata, MediaOfferItem};
use shar_ing_core::security::{compute_file_sha256, DeviceIdentity, PairedDeviceStore};
use shar_ing_core::transfer::OutgoingMediaFile;
use shar_ing_core::transport::{EngineEvent, TransportEngine};
use uuid::Uuid;

fn temp_test_dir(prefix: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!("{prefix}_{}", Uuid::new_v4()));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

#[tokio::test]
async fn pairing_and_bidirectional_photo_video_transfer_with_sha256() {
    let mac_dir = temp_test_dir("sharing_mac");
    let android_dir = temp_test_dir("sharing_android");
    let mac_downloads = mac_dir.join("downloads");
    let android_downloads = android_dir.join("downloads");

    let mac_id = DeviceIdentity::generate("MacBook Pro".into(), "macos".into()).unwrap();
    let android_id = DeviceIdentity::generate("Pixel 9".into(), "android".into()).unwrap();

    let mac_engine = Arc::new(TransportEngine::new(
        mac_id.clone(),
        PairedDeviceStore::in_memory(),
        mac_downloads.clone(),
    ));
    let android_engine = Arc::new(TransportEngine::new(
        android_id.clone(),
        PairedDeviceStore::in_memory(),
        android_downloads.clone(),
    ));

    let mac_port = mac_engine.start_server(0).await.unwrap();
    let mac_addr: SocketAddr = format!("127.0.0.1:{mac_port}").parse().unwrap();

    // 1. Unpaired device MUST be rejected before any transfer can occur.
    let sample_photo = android_dir.join("vacation.jpg");
    let photo_bytes: Vec<u8> = (0..(512 * 1024)).map(|i| (i % 251) as u8).collect();
    std::fs::write(&sample_photo, &photo_bytes).unwrap();

    let offer_item = MediaOfferItem {
        item_id: Uuid::new_v4().to_string(),
        file_name: "vacation.jpg".into(),
        size_bytes: photo_bytes.len() as u64,
        media_kind: MediaKind::Photo,
        mime_type: Some("image/jpeg".into()),
        sha256_hex: None,
        metadata: MediaMetadata::default(),
    };
    let err = android_engine
        .send_media_files(
            mac_addr,
            &mac_id.device_id,
            vec![OutgoingMediaFile {
                offer: offer_item.clone(),
                source_path: sample_photo.clone(),
            }],
            None,
        )
        .await
        .unwrap_err();
    assert!(matches!(err, SharingError::NotPaired(_)));

    // 2. Explicit pairing with matching 6-digit SAS code on both sides.
    let mut mac_events = mac_engine.subscribe_events();
    let mac_engine_clone = mac_engine.clone();
    let accept_pairing_task = tokio::spawn(async move {
        while let Ok(ev) = mac_events.recv().await {
            if let EngineEvent::PairingCodeGenerated {
                session_id,
                verification_code,
                is_incoming: true,
                ..
            } = ev
            {
                assert_eq!(verification_code.len(), 6);
                mac_engine_clone.respond_to_pairing(&session_id, true).unwrap();
                return verification_code;
            }
        }
        panic!("Did not receive incoming pairing event");
    });

    let mut android_events = android_engine.subscribe_events();
    let paired = android_engine
        .request_pairing(
            mac_addr,
            mac_id.device_id.clone(),
            mac_id.device_name.clone(),
            mac_id.platform.clone(),
        )
        .await
        .unwrap();
    let mac_code = accept_pairing_task.await.unwrap();

    // Verify Android saw the exact same 6-digit code!
    let mut android_code = String::new();
    while let Ok(ev) = android_events.try_recv() {
        if let EngineEvent::PairingCodeGenerated {
            verification_code,
            is_incoming: false,
            ..
        } = ev
        {
            android_code = verification_code;
            break;
        }
    }
    assert_eq!(android_code, mac_code);
    assert_eq!(paired.cert_fingerprint, mac_id.cert_fingerprint);

    // 3. Send a photo AND a multi-chunk video (1.5 MiB) Android -> Mac, with explicit receiver acceptance.
    let sample_video = android_dir.join("clip.mp4");
    let video_bytes: Vec<u8> = (0..(1536 * 1024)).map(|i| ((i * 17) % 256) as u8).collect();
    std::fs::write(&sample_video, &video_bytes).unwrap();

    let mut mac_events2 = mac_engine.subscribe_events();
    let mac_engine_clone2 = mac_engine.clone();
    let accept_offer_task = tokio::spawn(async move {
        while let Ok(ev) = mac_events2.recv().await {
            if let EngineEvent::IncomingOffer {
                transfer_id, items, ..
            } = ev
            {
                assert_eq!(items.len(), 2);
                mac_engine_clone2.respond_to_offer(&transfer_id, true).unwrap();
                return;
            }
        }
    });

    let video_offer = MediaOfferItem {
        item_id: Uuid::new_v4().to_string(),
        file_name: "clip.mp4".into(),
        size_bytes: video_bytes.len() as u64,
        media_kind: MediaKind::Video,
        mime_type: Some("video/mp4".into()),
        sha256_hex: None,
        metadata: MediaMetadata::default(),
    };

    let completed = android_engine
        .send_media_files(
            mac_addr,
            &mac_id.device_id,
            vec![
                OutgoingMediaFile {
                    offer: offer_item,
                    source_path: sample_photo.clone(),
                },
                OutgoingMediaFile {
                    offer: video_offer,
                    source_path: sample_video.clone(),
                },
            ],
            None,
        )
        .await
        .unwrap();
    accept_offer_task.await.unwrap();

    assert_eq!(completed.len(), 2);
    assert!(completed.iter().all(|c| c.verified));

    // Verify exact byte preservation and SHA-256 match on Mac downloads folder!
    let recv_photo = mac_downloads.join("vacation.jpg");
    let recv_video = mac_downloads.join("clip.mp4");
    assert_eq!(
        compute_file_sha256(&sample_photo).unwrap(),
        compute_file_sha256(&recv_photo).unwrap()
    );
    assert_eq!(
        compute_file_sha256(&sample_video).unwrap(),
        compute_file_sha256(&recv_video).unwrap()
    );
    assert_eq!(std::fs::read(&recv_photo).unwrap(), photo_bytes);
    assert_eq!(std::fs::read(&recv_video).unwrap(), video_bytes);

    let _ = std::fs::remove_dir_all(&mac_dir);
    let _ = std::fs::remove_dir_all(&android_dir);
}

#[tokio::test]
async fn transfer_rejection_does_not_write_files() {
    let dir_a = temp_test_dir("sharing_rej_a");
    let dir_b = temp_test_dir("sharing_rej_b");
    let downloads_b = dir_b.join("downloads");

    let id_a = DeviceIdentity::generate("Sender".into(), "macos".into()).unwrap();
    let id_b = DeviceIdentity::generate("Receiver".into(), "android".into()).unwrap();

    let store_a = PairedDeviceStore::in_memory();
    let store_b = PairedDeviceStore::in_memory();
    store_a
        .upsert(shar_ing_core::security::PairedDevice {
            device_id: id_b.device_id.clone(),
            device_name: id_b.device_name.clone(),
            platform: id_b.platform.clone(),
            cert_fingerprint: id_b.cert_fingerprint.clone(),
            paired_at_unix: 0,
        })
        .unwrap();
    store_b
        .upsert(shar_ing_core::security::PairedDevice {
            device_id: id_a.device_id.clone(),
            device_name: id_a.device_name.clone(),
            platform: id_a.platform.clone(),
            cert_fingerprint: id_a.cert_fingerprint.clone(),
            paired_at_unix: 0,
        })
        .unwrap();

    let engine_a = Arc::new(TransportEngine::new(id_a, store_a, dir_a.join("dl")));
    let engine_b = Arc::new(TransportEngine::new(id_b.clone(), store_b, downloads_b.clone()));
    let port_b = engine_b.start_server(0).await.unwrap();
    let addr_b: SocketAddr = format!("127.0.0.1:{port_b}").parse().unwrap();

    let mut events_b = engine_b.subscribe_events();
    let engine_b_clone = engine_b.clone();
    tokio::spawn(async move {
        while let Ok(ev) = events_b.recv().await {
            if let EngineEvent::IncomingOffer { transfer_id, .. } = ev {
                engine_b_clone.respond_to_offer(&transfer_id, false).unwrap();
                break;
            }
        }
    });

    let img = dir_a.join("test.png");
    std::fs::write(&img, b"fake-png-bytes").unwrap();
    let err = engine_a
        .send_media_files(
            addr_b,
            &id_b.device_id,
            vec![OutgoingMediaFile {
                offer: MediaOfferItem {
                    item_id: "1".into(),
                    file_name: "test.png".into(),
                    size_bytes: 14,
                    media_kind: MediaKind::Photo,
                    mime_type: Some("image/png".into()),
                    sha256_hex: None,
                    metadata: MediaMetadata::default(),
                },
                source_path: img,
            }],
            None,
        )
        .await
        .unwrap_err();

    assert!(matches!(err, SharingError::TransferRejected(_)));
    assert!(!downloads_b.join("test.png").exists());

    let _ = std::fs::remove_dir_all(&dir_a);
    let _ = std::fs::remove_dir_all(&dir_b);
}

#[tokio::test]
async fn auto_accept_receives_from_paired_device_without_prompt() {
    let dir_a = temp_test_dir("sharing_auto_a");
    let dir_b = temp_test_dir("sharing_auto_b");
    let downloads_b = dir_b.join("downloads");

    let id_a = DeviceIdentity::generate("Sender".into(), "macos".into()).unwrap();
    let id_b = DeviceIdentity::generate("Receiver".into(), "android".into()).unwrap();

    let store_a = PairedDeviceStore::in_memory();
    let store_b = PairedDeviceStore::in_memory();
    store_a
        .upsert(shar_ing_core::security::PairedDevice {
            device_id: id_b.device_id.clone(),
            device_name: id_b.device_name.clone(),
            platform: id_b.platform.clone(),
            cert_fingerprint: id_b.cert_fingerprint.clone(),
            paired_at_unix: 0,
        })
        .unwrap();
    store_b
        .upsert(shar_ing_core::security::PairedDevice {
            device_id: id_a.device_id.clone(),
            device_name: id_a.device_name.clone(),
            platform: id_a.platform.clone(),
            cert_fingerprint: id_a.cert_fingerprint.clone(),
            paired_at_unix: 0,
        })
        .unwrap();

    let engine_a = Arc::new(TransportEngine::new(id_a, store_a, dir_a.join("dl")));
    let engine_b = Arc::new(TransportEngine::new(id_b.clone(), store_b, downloads_b.clone()));
    engine_b.set_auto_accept_transfers(true);
    let port_b = engine_b.start_server(0).await.unwrap();
    let addr_b: SocketAddr = format!("127.0.0.1:{port_b}").parse().unwrap();

    let img = dir_a.join("auto.jpg");
    std::fs::write(&img, b"auto-accepted-photo-bytes").unwrap();
    let completed = engine_a
        .send_media_files(
            addr_b,
            &id_b.device_id,
            vec![OutgoingMediaFile {
                offer: MediaOfferItem {
                    item_id: "auto-1".into(),
                    file_name: "auto.jpg".into(),
                    size_bytes: 25,
                    media_kind: MediaKind::Photo,
                    mime_type: Some("image/jpeg".into()),
                    sha256_hex: None,
                    metadata: MediaMetadata::default(),
                },
                source_path: img,
            }],
            None,
        )
        .await
        .unwrap();

    assert_eq!(completed.len(), 1);
    assert!(completed[0].verified);
    assert_eq!(
        std::fs::read(downloads_b.join("auto.jpg")).unwrap(),
        b"auto-accepted-photo-bytes"
    );

    let _ = std::fs::remove_dir_all(&dir_a);
    let _ = std::fs::remove_dir_all(&dir_b);
}

#[tokio::test]
async fn unpair_propagates_to_peer_immediately() {
    let dir_a = temp_test_dir("sharing_unpair_a");
    let dir_b = temp_test_dir("sharing_unpair_b");

    let id_a = DeviceIdentity::generate("MacBook".into(), "macos".into()).unwrap();
    let id_b = DeviceIdentity::generate("Android".into(), "android".into()).unwrap();

    let store_a = PairedDeviceStore::in_memory();
    let store_b = PairedDeviceStore::in_memory();
    store_a
        .upsert(shar_ing_core::security::PairedDevice {
            device_id: id_b.device_id.clone(),
            device_name: id_b.device_name.clone(),
            platform: id_b.platform.clone(),
            cert_fingerprint: id_b.cert_fingerprint.clone(),
            paired_at_unix: 0,
        })
        .unwrap();
    store_b
        .upsert(shar_ing_core::security::PairedDevice {
            device_id: id_a.device_id.clone(),
            device_name: id_a.device_name.clone(),
            platform: id_a.platform.clone(),
            cert_fingerprint: id_a.cert_fingerprint.clone(),
            paired_at_unix: 0,
        })
        .unwrap();

    let engine_a = Arc::new(TransportEngine::new(id_a.clone(), store_a, dir_a.join("dl")));
    let engine_b = Arc::new(TransportEngine::new(id_b.clone(), store_b, dir_b.join("dl")));
    let port_b = engine_b.start_server(0).await.unwrap();
    let addr_b: SocketAddr = format!("127.0.0.1:{port_b}").parse().unwrap();

    let mut events_b = engine_b.subscribe_events();
    engine_a
        .notify_unpair(addr_b, id_b.cert_fingerprint.clone())
        .await
        .unwrap();

    // Wait for B to process the authenticated Unpair notification.
    let ev = tokio::time::timeout(std::time::Duration::from_secs(3), events_b.recv())
        .await
        .unwrap()
        .unwrap();
    assert!(matches!(
        ev,
        EngineEvent::DeviceUnpaired { ref device_id, .. } if device_id == &id_a.device_id
    ));
    assert!(engine_b.paired_store.get(&id_a.device_id).is_none());

    let _ = std::fs::remove_dir_all(&dir_a);
    let _ = std::fs::remove_dir_all(&dir_b);
}
