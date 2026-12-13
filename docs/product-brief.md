# Ürün özeti · JKGoingX

**Çalışma adı** JKGoingX  
**Platformlar** Web · Linux · macOS · Windows · iOS · Android  
**Teknoloji** Flutter (Dart) · **İlk sürüm** Çevrimdışı MVP

## Ürün vaadi

“Bugün çizime yalnızca 15 dakika ayırdım. Ama eskiz defterim üzerinde toplam 6 saat 40 dakika çalışmışım.”

JKGoingX (*Just Keep Going — Cross-Platform*), kişinin bir işe döndüğünde önceki emeğini görmesini sağlar. Kullanıcı bir görev seçer, çalışırken süreyi başlatır ve işi bıraktığında durdurur. Her oturum aynı görevin toplamına eklenir. Motivasyon varsayımımız, küçük çalışmaların biriktiğini görmenin o işe yeniden başlamayı kolaylaştırmasıdır.

## Kimin için?

Bir beceriye veya kişisel projeye birkaç hafta boyunca kısa oturumlarla dönen ve “Buna şimdiye kadar kaç saat verdim?” sorusuna cevap arayan, telefonunda ya da bilgisayarında aynı sade deneyimi isteyen kişiler için. Örneğin çizim öğrenen biri **Çizim** konusunun altında **Eskiz defteri** ve **Portre çalışması** görevlerini ayrı ayrı takip eder. Bu görevler tekrar tekrar çalışılabilen işlerdir.

## İlk kullanımda alınacak değer

Kullanıcı ilk görevini yalnızca adını yazarak oluşturabilir. Konu seçmek isteğe bağlıdır. İlk oturumu durdurduğu anda — durdurma, göreve geçiş veya görevi tamamlama ile de olsa — hem az önceki katkısını hem de güncel toplamı görür. Ertesi gün uygulamayı açtığında bu toplam görev adının yanında onu karşılar.

## MVP özellikleri

| Özellik | Kullanıcının göreceği davranış |
| --- | --- |
| Görev ve konu | Görev oluşturur, adını değiştirir ve isterse bir konu altında toplar. Konuyu yeniden adlandırabilir veya silebilir; aynı adlı konu (boşluklar ve büyük/küçük harf yok sayılarak) yeniden oluşturulmaz, mevcut konu kullanılır. Konu başlığında o konudaki görevlerin toplam süresini görür. |
| Tek dokunuşla / tıkla takip | Görev satırından sayacı başlatır veya durdurur. Aynı anda tek görevde çalışabilir. Ekran kilitlense, sekme kapansa veya uygulama yeniden açılsa da geçen zaman hesaba katılır. |
| Toplam süre | Görev listesinde toplam süreyi, görev detayında bu toplamı oluşturan oturumları görür. Devam eden oturum da canlı toplama dahildir. |
| Oturum düzeltme | Sayacı açık unuttuğunda devam eden veya bitmiş oturumun başlangıç ve bitişini düzeltebilir, yanlış kaydı onay vererek silebilir. Toplamlar yeniden hesaplanır. |
| Görevi tamamlama | Tamamladığı işi ayrı listede bulur, emeğini görmeye devam eder ve isterse yeniden açar. |
| Görevi silme | Görev ayrıntılarından silebilir. Onay verildiğinde görev ve ona ait oturumlar kalıcı olarak kaldırılır. |
| Cihazda saklama | Hesap açmadan ve çevrimdışı kullanır. Kayıtlar yalnızca uygulamanın çalıştığı bu cihazda (web'de ilgili tarayıcı profilinde) yerel olarak tutulur. |

## Ürün odağı ve sonraki adımlar

JKGoingX’in temel sorusu “Bu işe bugüne kadar toplam ne kadar zaman ayırdım?” Kullanıcı oturumun ne zaman başlayıp biteceğine kendisi karar verir. Pomodoro ürün planında yer almıyor.

- **Planlanan geliştirmeler** çoklu dil desteği, kullanıcının kendi verilerini dışa aktarabilmesi ve widget desteğidir. Bunlar için henüz bir teslim sırası belirlenmedi.
- **iOS Live Activity** ilk sürümde yalnızca iOS'ta sunulur: çalışan sayaç kilit ekranında ve Dinamik Ada'da gösterilir; sayaç kapalıyken kilit ekranı widget'ı ve iOS 18 denetim simgesi son görevi (veya seçili görevi) tek dokunuşla başlatır, çalışan sayaç kilit ekranından parmak izi istemeden durdurulabilir. Tüm kilit ekranı işlemleri dokunma anındaki UTC zaman damgasıyla kaydedilir ve uygulama açıldığında ya da öne geldiğinde Drift veritabanına kronolojik sırayla işlenir. Diğer platformlarda kilit ekranı eşdeğeri yoktur; bu fark bilinçli bir platform paritesi sınırıdır.
- **Şimdilik bekleyenler** istatistik ve grafik ekranları, kullanıcı hesabı ve bulut senkronizasyonudur. Uygulama hesap gerektirmeden çalışır ve kayıtları cihazda tutar.
- **MVP dışında kalan diğer özellikler** planlama takvimi, alt görevler, seriler, rozetler, bildirimler, ekip kullanımı ve sistem tepsisi entegrasyonudur.

## Pilot sürümde başarı ölçütü

Beş hedef kullanıcıyla (mobil ve masaüstü/web karışık) bir haftalık pilot önerilir. İlk görüşmede en az dört kişinin yardım almadan bir görev oluşturup oturumu kaydetmesi ve görev toplamını doğru söylemesi hedeflenir. Hafta sonunda en az üç kişinin aynı göreve farklı bir günde dönmüş olması ve toplamı görmenin bu kararda nasıl bir rol oynadığını anlatabilmesi, motivasyon varsayımını değerlendirmeye yarar. Ölçüm gönüllü görüşmeyle yapılır. Uygulama kullanım verisi göndermez.

[Ekranlar ve etkileşimler](ekran-akislari.md) · [Sistem tasarımı ve sürüm kontrolleri](sistem-tasarimi.md) · [Ajan kurulumu](ajan-kurulumu.md)
