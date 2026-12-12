# JKGoingX

**JKGoingX** (*Just Keep Going — Cross-Platform*), bir göreve veya beceriye ayırdığın toplam süreyi cihazda yerel ve çevrimdışı olarak takip etmeni sağlayan çok platformlu Flutter uygulamasıdır.

## Hedef Platformlar
- **Web** (PWA / Tarayıcı)
- **macOS** Desktop
- **Windows** Desktop
- **Linux** Desktop
- **iOS** Mobile
- **Android** Mobile

## Dokümantasyon
- [Ürün özeti](docs/product-brief.md)
- [Ekranlar ve etkileşimler](docs/ekran-akislari.md)
- [Sistem tasarımı ve kabul senaryoları](docs/sistem-tasarimi.md)
- [Alt ajan ve beceri kurulumu](docs/ajan-kurulumu.md)
- [Ajan yönergeleri](AGENTS.md)

## Hızlı Başlangıç

```bash
flutter doctor
flutter pub get
flutter analyze
flutter test
```

Çalıştırma örnekleri:
```bash
flutter run -d chrome   # Web
flutter run -d macos    # macOS Desktop
```

## Web veritabanı

`web/sqlite3.wasm` dosyası [sqlite3 3.9.3 sürümünden](https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.9.3/sqlite3.wasm) gelir. SHA-256 değeri `e7451780e78c56ff864fe9317a0fbcd6aeb2e8de3beba7f5efd963202f7ec3d9`. SQLite paketi güncellendiğinde yeni dosyayı paketin `lib/src/hook/asset_hashes.dart` kaydıyla doğrula.

`web/drift_worker.js` kilitli Drift 2.36.0 paketiyle derlendi. Drift sürümü değiştiğinde proje kökünde worker'ı yeniden üret ve iki dosyanın Web çıktısına kopyalandığını kontrol et.

```bash
flutter pub get
mkdir -p build
dart compile js -O4 --no-source-maps -o build/drift_worker.js tool/drift_worker.dart
cp build/drift_worker.js web/
flutter build web --no-pub
cmp web/sqlite3.wasm build/web/sqlite3.wasm
cmp web/drift_worker.js build/web/drift_worker.js
```
