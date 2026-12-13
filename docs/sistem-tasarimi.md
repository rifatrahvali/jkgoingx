# Cross-platform sistem tasarımı

## Mimari karar

JKGoingX, **Flutter (Dart 3)** ile tek kod tabanından 6 platformu (**Web, Linux, macOS, Windows, iOS, Android**) hedefler.

Katmanlı mimari uygulanır:
1. **UI Katmanı (`lib/ui/`):** Flutter widget'ları kullanıcı eylemlerini uygulama/oturum servisine iletir; doğrudan veritabanı sorgusu çalıştırmaz.
2. **Domain / Servis Katmanı (`lib/domain/`):** Başlatma, durdurma, görev değiştirme, oturum düzeltme, çakışma doğrulama ve süre hesaplama kurallarını uygular. Saat bağımlılığı (`Clock`) soyutlanır; böylece birim testleri deterministik çalışır.
3. **Veri Katmanı (`lib/data/`):** **Drift** (SQLite) yerel kalıcılığı sağlar. Mobil ve masaüstünde yerel SQLite dosyası (`drift_flutter` ve sqlite3 kancaları), Web'de ise tarayıcı içi WASM SQLite + IndexedDB/OPFS kullanılır. Eski `sqlite3_flutter_libs` paketi 0.6.0 sonrası bakım dışı (EOL) bir no-op hâline geldiği için doğrudan bağımlılık olarak kullanılmaz; gerekirse `drift_flutter` üzerinden geçişli olarak gelir.

Uygulama açılışta etkin oturumu depodan okur. Hiçbir ağ çağrısı, bulut eşitlemesi, hesap veya analitik yoktur.

## Veri modeli

| Varlık | Alanlar ve kurallar |
| --- | --- |
| Konu (`topics`) | `id` (UUID metin), `name` (boş olamaz), `created_at` (UTC ms). Bir konunun birden çok görevi olabilir. Aynı normalize ada (trim + harf büyüklüğü duyarsız) sahip ikinci konu oluşturulmaz; mevcut konu yeniden kullanılır. Konu silinirse görevleri konusuz kalır. |
| Görev (`tasks`) | `id` (UUID metin), `name` (boş olamaz), `topic_id` (isteğe bağlı, `ON DELETE SET NULL`), `created_at` (UTC ms), `completed_at` (isteğe bağlı UTC ms). |
| Oturum (`sessions`) | `id` (UUID metin), `task_id` (zorunlu, `ON DELETE CASCADE`), `started_at` (UTC ms), `ended_at` (isteğe bağlı UTC ms). `ended_at IS NULL` etkin oturumu ifade eder. |

- Aynı anda en fazla bir etkin oturum olabilir; bu kural veritabanında kısmi unique indeksle de korunur. Bozuk/legacy bir depoda birden fazla etkin kayıt bulunursa açılışta onarılır: en son başlayan aktif kalır, öncekiler bir sonraki etkin oturumun başlangıcında kapatılır.
- Toplam süre ayrı bir sütuna yazılmaz. Görev listesi toplamları okuma anında SQL toplamıyla (`SUM`) türetilir; toplamlar için yine de oturum kayıtları tek doğruluk kaynağıdır. Görev toplamı, bitmiş oturumların tam süreleri ile etkin oturumda geçen sürenin toplamıdır.
- Konu toplamı, tamamlananlar dahil o konudaki tüm görevlerin toplamından türetilir. Böylece geçmişteki bir düzeltme tüm ekranlara aynı hesap üzerinden yansır.
- Tamamlanma zamanı olan görevler **Tamamlananlar** listesinde en yeni tamamlanma zamanından başlayarak gösterilir. Yeniden açma `completed_at` alanını temizler; görev ve oturum geçmişi korunur.
- Görevi silme, görevi ve ona ait tüm oturumları tek veritabanı işleminde (`transaction`) kaldırır. Oturumlar önce açıkça silinir; silme yalnızca yabancı anahtar `CASCADE` davranışına bırakılmaz (bazı depolama arka uçlarında FK etkin olmayabilir).

## Sayacın yaşam döngüsü

1. **Başlat.** Servis, görevin açık olduğunu, etkin oturum bulunmadığını ve yeni başlangıcın bitmiş kayıtlarla çakışmadığını doğrular (cihaz saati geri alınmışsa başlatma reddedilir). Başlangıç anını UTC olarak kaydeder. Ekran başarılı kayıttan sonra çalışma durumuna geçer.
2. **Çalıştır.** Ekran görünürken sayaç, kayıtlı başlangıç ile şimdiki an arasındaki farkı gösterir. Arka planda saniye sayan bir süreç gerekmez. Ekran kilitlenince, tarayıcı sekmesi kapanınca veya uygulama yeniden başlatılınca aynı başlangıç kullanılır.
3. **Durdur.** Servis bitiş anını kaydeder. Art arda tıklamaların/dokunmaların ikinci bir kayıt üretmesini önlemek için yazma işlemleri tek bir seri kuyrukta yürütülür ve her işlem etkin durumu veritabanı işlemi içinde yeniden kontrol eder.
4. **Görev değiştir.** Önceki bitiş ve yeni başlangıç için aynı UTC zaman değeri kullanılır. İki değişiklik tek veritabanı işleminde yazılır. Aktif görevi tamamlamak da oturumu bitirme ve görevi tamamlama için tek işlem kullanır.
5. **Hata.** Yazma başarısızsa veritabanı işlemi geri alınır (`rollback`). Ekran depodaki son geçerli durumu gösterir ve yeniden deneme sunar.

Zamanlar mutlak UTC anı olarak tutulur, yerel saate yalnızca gösterimde çevrilir. Düzenlenen bir oturumun bitişi başlangıçtan sonra ve en geç şimdi olmalıdır. Aralık başka bir görevdeki oturum dahil hiçbir oturumla çakışamaz. Bir oturumun bitişi diğerinin başlangıcına eşit olabilir. Cihaz saati elle geri alınmış ve bitiş başlangıçtan önceye düşmüşse kullanıcıya saatleri kontrol etmesi bildirilir; canlı sayaç bu durumda süreyi sessizce sıfır göstermek yerine uyarı durumunu belirtir. Saatin ileri alınması süreyi büyütebilir: 24 saati aşan bir oturum, kullanıcı ayrıca onaylamadan kaydedilemez; kullanıcı kaydı oturum detayından düzeltebilir. Okuma akışında tutarsız (geçmişe dönük veya ileride biten) kayıtlar maskelenmez, uyarı olarak işaretlenir.

## iOS kilit ekranı etkileşimi

Widget uzantısı (`TimerActivity`) ana uygulamadan ayrı süreçte çalıştığı için Drift veritabanına doğrudan yazmaz. İki target, `group.com.jkgoingx.jkgoingx` App Group'unu paylaşır: uzantı buraya çalışan oturum ve açık görevlerden oluşan anlık görünümü (snapshot) okur, her kilit ekranı işlemini benzersiz `commandId`, tip (`start`/`stop`), görev/oturum kimliği ve dokunma anındaki UTC zaman damgasıyla (`timestampUtcMs`) bekleyen komut kuyruğuna ekler. Tüm düğmeler `openAppWhenRun = false` ve `authenticationPolicy = .alwaysAllowed` kullandığından kilit ekranında Touch ID istenmez; Live Activity kartı ve Dynamic Island genişletilmiş görünümü Durdur, durdurulmuş durumda Devam Et/Kapat sunar; kilit ekranı widget'ı (`accessoryRectangular`/`accessoryCircular`, görev seçimi `WidgetConfigurationIntent` + `AppEntity`, seçim yoksa son görev) ve iOS 18 `ControlWidget` kapalıyken Başlatır.

Kuyruk, uygulama canlıyken Darwin bildirimiyle, değilse açılışta/`resumed` olduğunda işlenir: komutlar `clock.now()` ile değil kayıtlı zaman damgalarıyla ve kronolojik sırayla, her biri (tek etkin oturum, çakışma ve 24 saat kuralı dahil) aynı seri yazma kuyruğunda ayrı işlem olarak uygulanır. Geçersiz/çakışan komut atlanıp loglanır; kuyruk işlenmeden veritabanı anlık görünümü iOS'a geri senkronize edilmez, böylece eski snapshot kilit ekranı durumunu ezemez. Onaylanan komutlar kuyruktan düşülür; geçici depolama hatasında komut bir sonraki çalıştırmaya kalır.

## Yerel veri sınırı

- **iOS / macOS:** Uygulamanın özel `Application Support` alt klasörü kullanılır; yedekleme dışında tutma bayrağı (`NSURLIsExcludedFromBackupKey`) uygulanır.
- **Android:** Uygulamanın özel iç depolama dizini kullanılır; `AndroidManifest.xml` içinde `android:allowBackup="false"` tanımlanır.
- **Windows / Linux:** Uygulamaya özel yerel veri klasörü (`getApplicationSupportDirectory()`) kullanılır.
- **Web:** Tarayıcının yerel depolaması (IndexedDB / OPFS) kullanılır; sunucuya hiçbir veri gönderilmez.

## MVP teslim sırası

1. Veri modeli (Drift), saat soyutlaması, oturum servisi ve birim testleri.
2. Görev ekleme, kalıcı başlatma/durdurma, toplamlar ve ana liste (mobil + geniş ekran yerleşimi).
3. Görev detayı, oturum geçmişi, oturum düzeltme/silme, görev tamamlama ve silme.
4. Erişilebilirlik, klavye gezinmesi ve hedeflenen platformlarda kabul testleri.

## Yayın öncesi kabul senaryoları

| Deneme | Beklenen sonuç |
| --- | --- |
| Çevrimdışı bir görev aç, iki ayrı 15 ve 25 dakikalık oturum kaydet, uygulamayı yeniden aç | Görev toplamı 40 dk, geçmişte iki kayıt. |
| Aynı konuya ikinci görevde 10 dk ekle, ilk görevi tamamla | Konu toplamı 50 dk. Tamamlanan ilk görevin geçmişi korunur. |
| Etkin sayacı olan görevi tamamla, uygulamayı yeniden aç ve görevi yeniden aç | Sayaç durur. Tamamlananlar listesi son toplamı gösterir. Görev ana listeye geçmişiyle döner. |
| Oturumları olan bir görevi silip uygulamayı yeniden aç | Görev ve oturumları depodan kalkar. Diğer görevlerin toplamı ve sayaç durumu korunur. |
| Çalışırken uygulamayı/sekmeyi kapatıp yeniden aç | Tek etkin oturum sürer. Kapalı geçen süre toplama dahildir. |
| Başlat’a hızlıca iki kez dokun/tıkla, ardından başka göreve geç | Tek etkin oturum vardır. Geçiş anında süre iki kez sayılmaz. |
| 25 dakikalık kaydı 20 dakikaya düzelt, sonra sil | İlk görev toplamı önce 35 dk, sonra 15 dk olur. Konu toplamı aynı farklarla azalır. |
| Geçmiş kaydın sonunu sonraki oturumun içine taşı | Düzenleme gerekçesiyle reddedilir. Önceki kayıt korunur. |
| Depo yazma hatasını görev geçişinde simüle et | Eski görev etkin kalır. Yeni görev için kısmi kayıt oluşmaz. |
| Dar (< 720px) ve geniş (>= 720px) pencere boyutlarında tüm akışları dene | Taşma (overflow) olmaz, klavye ve ekran okuyucu etiketleri tutarlı çalışır. |
| Ağ trafiğini incele | Uygulama süre kayıtlarını hiçbir uç noktaya iletmez. |
