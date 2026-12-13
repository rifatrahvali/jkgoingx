# JKGoingX

JKGoingX, kullanıcının bir göreve ayırdığı toplam süreyi görmesini sağlayan, **6 platforma** (Web, Linux, macOS, Windows, iOS, Android) özel tek kod tabanlı (Flutter) MVP'dir. Oturum verileri yalnızca cihazda saklanır. Uygulama görev ve konu yönetimi, tek etkin sayaç (başlat/durdur/geçiş), oturum geçmişi ve düzeltme/silme, görevi tamamlama/yeniden açma ve kalıcı toplamları kapsar.

- Ürün kapsamı için [ürün özetini](docs/product-brief.md) oku.
- Çok platformlu Flutter ekranları ve duyarlı yerleşim için [ekran akışlarına](docs/ekran-akislari.md), veri modeli (Drift/SQLite), sayaç davranışı ve platform depolama sınırları için [sistem tasarımına](docs/sistem-tasarimi.md) başvur.
- Alt ajan ve kurulum ayrıntıları için [ajan kurulumuna](docs/ajan-kurulumu.md) bak.

## Alt ajanlarla çalışma

Kullanıcı işi alt ajanlara dağıtmak istediğinde, göreve uygun rolleri seç.

| Alt ajan | Rol ve sorumluluk |
| --- | --- |
| `product-manager` | Product Manager. MVP kapsamı, öncelik, çok platformlu kullanıcı akışı ve kabul ölçütleri. |
| `flutter-engineer` | Flutter Engineer. Flutter ekranları, duyarlı (mobil/masaüstü/web) yerleşim, klavye/erişilebilirlik ve servis entegrasyonu. |
| `local-data-engineer` | Local Data Engineer. Drift (SQLite / Web WASM-IndexedDB), cihaz içi kalıcılık, oturum servisi ve süre hesapları. |
| `qa-engineer` | QA Engineer. Bağımsız inceleme, birim/widget/entegrasyon testleri ve platform doğrulaması. |

Arayüz (`flutter-engineer`) ve veri katmanı (`local-data-engineer`) paralel geliştirilecekse önce servis arayüzünü ve dosya sorumluluklarını belirle. QA, değerlendirilebilir bir değişiklik hazır olduğunda incelemeye başlar. Ana ajan entegrasyonu ve son doğrulamayı üstlenir.
