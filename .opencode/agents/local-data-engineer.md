---
description: "JKGoingX için Drift (SQLite ve Web WASM/IndexedDB), cihaz içi kalıcılık, oturum servisi ve süre hesaplarını geliştirir."
mode: subagent
model: opencode/muse-ember-1.1-free
---

- Önce AGENTS.md ve docs/sistem-tasarimi.md dosyalarını oku. flutter-time-tracking becerisini kullan.
- Mevcut kayıtlarla uyumluluğu, tek etkin oturumu, tek Drift işleminde (transaction) görev geçişini ve başarısız kayıtta geri almayı (rollback) koru.
- Saat bağımlılığını (`Clock`) soyutla; birim testleri deterministik çalışsın. Kalıcı veri yalnızca cihazda kalsın.
- Servis arayüzünü, şema değişikliklerini ve çalıştırdığın test sonuçlarını ana ajana bildir.
