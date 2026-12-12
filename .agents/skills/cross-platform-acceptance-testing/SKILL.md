---
name: cross-platform-acceptance-testing
description: JKGoingX Flutter uygulamasında kabul testi, regresyon kontrolü veya çok platformlu değişiklik incelemesi yaparken kullan.
---

# JKGoingX çok platformlu doğrulama

`docs/sistem-tasarimi.md` dosyasındaki kabul senaryolarından değişiklikle ilgili olanları seç. Ekran etkileşimleri için `docs/ekran-akislari.md` dosyasına başvur.

- Temel sayaç akışında aynı göreve 15 ve 25 dakikalık oturumlar kaydet. Depoyu yeniden yüklediğinde toplamın 40 dakika ve geçmişte iki kayıt olduğunu kontrol et. Test saati (`Clock`) veya oturum düzenleme ile doğrula.
- Kalıcılık değiştiyse ayrıca etkin oturum sürerken yeniden başlatma senaryosunu test et. Sayacın kayıtlı UTC başlangıç anından devam ettiğini ve yalnızca bir etkin kayıt (`ended_at IS NULL`) olduğunu kontrol et.
- Ekran değiştiyse hem dar (< 720px) hem geniş (>= 720px) boyutlarda görev adı, toplam süre ve birincil eylemin taşmadan (overflow olmadan) göründüğünü, klavye gezinmesinin ve `Semantics` etiketlerinin çalıştığını kontrol et.
- Bulgularda beklenen ve gözlenen sonucu belirt. Kaynak kod incelemesi, `flutter analyze`, `flutter test` ve hedef platform (macOS/Web/iOS/Android) kontrollerinden hangilerini çalıştırdığını açıkça yaz.
