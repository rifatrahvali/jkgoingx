# Ekranlar ve etkileşimler

## Çok platformlu yerleşim ilkesi

- **Dar ekranlar (iOS, Android, dar Web/Desktop pencereleri < 720px):** Tek sütunlu liste; göreve dokununca detay ekranına geçilir.
- **Geniş ekranlar (macOS, Windows, Linux, geniş Web >= 720px):** İki sütunlu master-detail yerleşimi; solda **Aktif / Biten** listesi, sağda seçili görevin detayı ve oturum geçmişi açılır.
- **Giriş yöntemleri:** Dokunma, fare tıklaması ve klavye gezinmesi (Tab, Enter, Space, Escape) eşit derecede desteklenir. Escape dar ekranda detaydan geri döner; geniş ekranda seçimi kaldırır ve odak seçilen görevin detayına taşınır.

## Ana ekran · Aktif

İlk açılışta “Neye vakit ayırıyorsun?” sorusu ve **İlk görevini ekle** düğmesi görünür. Dar ekranda alttaki **Aktif / Biten** kontrolünün yanındaki **+** düğmesi görev formunu açar. **Hızlı fikirler** içinden seçilen ad kaydetmeden önce değiştirilebilir. Ekleme formunda görev adı zorunlu, konu isteğe bağlıdır. Boşluklardan oluşan ad kaydedilemez. Kullanıcı mevcut bir konuyu seçebilir veya aynı formdan konu oluşturabilir.

İlk görev formunda kullanıcının platformuna uygun kısa yerel saklama notu gösterilir:
- Mobil/Masaüstü: “Kayıtların yalnızca bu cihazda saklanır. Uygulamayı veya verisini silersen kayıtların da silinir.”
- Web: “Kayıtların bu tarayıcıda yerel olarak saklanır. Tarayıcı verilerini temizlersen kayıtların da silinir.”

Görevler konu altında gruplanır. Hiçbir görevde konu yoksa liste doğrudan görevlerle başlar. Konulu görevlerle birlikte gösterilen konusuz görevler **Diğer görevler** altında görünür. Her satırda görev adı, toplam süre ve **Başlat** ya da **Durdur** düğmesi bulunur. Görev satırına tıklamak/dokunmak detayı açar. Konu başlığındaki süre, tamamlananlar dahil tüm görevlerin toplamıdır. Başlıkta bu kapsam “Tüm görevler” etiketiyle belirtilir.

## Çalışırken

Başlatılan görevde düğme **Durdur** olur. Görev satırı ve detay ekranı “Sayaç açık · 24:38” biçiminde yalnızca etkin oturumun süresini gösterir. Bir saatten sonra saat hanesi eklenir. Birikmiş toplam ayrı gösterilir. Kullanıcı başka bir görevde **Başlat** derse uygulama “Eskiz defteri oturumunu durdurup Portre çalışması’na geçilsin mi?” diye sorar. **Geç** iki işlemi aynı anda yapar ve durdurulan görev için de “X eklendi · Toplam Y” geri bildirimini gösterir. **Vazgeç** mevcut sayacı çalışır bırakır.

Önceden 6 sa 25 dk birikmiş bir görevde 15 dakikalık oturum durdurulunca “15 dk eklendi · Toplam 6 sa 40 dk” görünür. Bir dakikanın altındaki pozitif süre “1 dk’dan az”, henüz çalışılmamış görev “0 dk” olarak gösterilir. Toplam, oturumların tam süreleri toplandıktan sonra aşağı yuvarlanır.

## Görev detayı

En üstte görev adı ve büyük puntolu toplam, hemen altında sayaç düğmesi bulunur. **Çalışma geçmişi** listesi en yeni tarihli kayıtla başlar. Her kayıtta yerel tarih, başlangıç, bitiş ve süre yer alır. Gece yarısını geçen kayıtta iki tarih de gösterilir.

Oturuma tıklamak/dokunmak düzenlemeyi açar. Sayaç açık unutulduysa kullanıcı devam eden oturumun gerçek başlangıç ve bitiş zamanlarını girip kaydedebilir; devam eden oturumda bitiş alanı dialog açıkken canlı ilerler (kullanıcı değiştirirse canlı ilerleme durur). Bu işlem sayacı durdurur ve görev toplamını günceller. Geçersiz saat aralığında form gerekçeyi gösterir. **Kaydet** geçerli değişikliği uygular.

**Oturumu sil** onay ister. Görev menüsünden **Tamamla** seçilir. Sayaç açıksa **Durdur ve tamamla** onayı alınır ve tamamlanan oturumun katkısı “X eklendi · Toplam Y” bildirimiyle gösterilir. **Görevi sil** seçildiğinde onay metni görevin ve bütün oturumlarının kalıcı olarak silineceğini belirtir. Silme, bu göreve ait etkin sayacı da kaldırır.

## Biten

Ana ekrandaki **Biten** ayrı bir liste/sekme açar. Her satır görev adını ve toplam süreyi gösterir. En son tamamlanan görev üsttedir. Göreve tıklayarak oturum geçmişi görülebilir. Görev menüsünden **Yeniden aç** seçildiğinde görev, toplam süresi ve geçmişiyle **Aktif** listesine döner. Kullanıcı **Başlat** düğmesine bastığında yeni bir oturum başlar.

## Erişilebilirlik ve okunabilirlik

Sayaç durumu yalnızca renkle değil yazı ve simgeyle de anlaşılır. Ekran okuyucular (VoiceOver, TalkBack, NVDA, Orca) düğmeyi görev adı ve eylemiyle okur (“Eskiz defteri, sayacı durdur”). Büyük metin boyutunda süre ve eylem alt satıra geçebilir; taşma (RenderFlex overflow) oluşmaz. Canlı sayaç ekran okuyucunun duyurusunu her saniye kesmez. Temel dokunma hedefleri en az 48px’tir, klavye odak çerçevesi WCAG 3:1 kontrast sınırını karşılar ve sistem yüksek kontrast ayarı ayrıca uygulanır.
