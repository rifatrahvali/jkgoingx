---
name: flutter-time-tracking
description: JKGoingX Flutter uygulamasında görev sayacı, oturum geçmişi, toplam süre veya Drift/SQLite yerel kalıcılığı üzerinde çalışırken kullan.
---

# JKGoingX zamanlayıcısı ve yerel kalıcılık

Önce `docs/sistem-tasarimi.md` dosyasını oku. Etkileşim değişiyorsa `docs/ekran-akislari.md` dosyasına da başvur.

- Etkin oturumun başlangıcını UTC milisaniye olarak kalıcı sakla. Uygulama/sekme yeniden açıldığında başlangıçtan itibaren geçen süreyi hesapla. Görüntüyü yenileyen UI zamanlayıcısı (`Timer`) modelde süre biriktirmesin.
- Süreyi değiştiren işlemleri tek servis üzerinden seri kuyrukta yürüt. Bir görevden diğerine geçerken aynı UTC zaman değerini iki kayıt için kullan ve ikisini tek Drift `transaction` içinde kaydet. Toplamları oturumlardan türet, gösterim yuvarlamasını toplamdan sonra uygula.
- Depo yalnızca cihazda kalsın (ağ çağrısı yok). Mobilde/masaüstünde yerel SQLite dosyası, Web'de tarayıcı yerel deposu (WASM SQLite / IndexedDB) kullanılır; iOS/macOS yedekleme dışı bırakma ve Android `allowBackup="false"` kurallarını koru.
- Değişikliğe bağlı olarak tekrar başlatma, hızlı çift tıklama/dokunma, çakışan oturum düzenleme veya başarısız yazma (`rollback`) sonrasında durumun tutarlı kaldığını birim testleriyle doğrula.
